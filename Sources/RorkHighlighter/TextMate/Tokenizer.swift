/// Describes one token of a line.
struct TextMateToken: Sendable {
    /// Holds the UTF-8 offset where the token starts within its line.
    let start: Int

    /// Holds the UTF-8 offset where the token ends within its line.
    ///
    /// The last token of a line may end one byte past the line, where the
    /// tokenizer saw the newline it appends.
    let end: Int

    /// Holds the scopes that apply to the token.
    let scopes: ScopeStack
}

/// Holds the tokens of one line and the state the next line starts from.
struct LineTokenization: Sendable {
    /// Holds the line's tokens in order, without gaps.
    let tokens: [TextMateToken]

    /// Holds the regions still open at the end of the line.
    let state: StateStack
}

/// Tokenizes lines the way vscode-textmate does.
extension TextMateGrammar {
    /// Tokenizes one line.
    ///
    /// - Parameters:
    ///   - line: The line's text without its line break.
    ///   - state: The state the previous line ended in, or `nil` for the
    ///     document's first line.
    /// - Returns: The line's tokens and the state for the next line.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern the line reaches does not compile.
    func tokenizeLine(
        _ line: String,
        after state: StateStack?
    ) throws(TextMateError) -> LineTokenization {
        try tokenizeLine(utf8: Array(line.utf8), after: state)
    }

    /// Tokenizes one line given as UTF-8.
    ///
    /// - Parameters:
    ///   - line: The line's UTF-8 bytes without its line break.
    ///   - state: The state the previous line ended in, or `nil` for the
    ///     document's first line.
    /// - Returns: The line's tokens and the state for the next line.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern the line reaches does not compile.
    func tokenizeLine(
        utf8 line: [UInt8],
        after state: StateStack?
    ) throws(TextMateError) -> LineTokenization {
        var bytes = line
        bytes.append(UInt8(ascii: "\n"))
        let subject = ScannerSubject(bytes: bytes)

        let isFirstLine: Bool
        let stack: StateStack
        if let state {
            isFirstLine = false
            stack = state.resettingPositions
        } else {
            isFirstLine = true
            let scopes = ScopeStack(
                parent: nil,
                scopeName: rule(rootRuleID).name?.template ?? "unknown"
            )
            stack = StateStack(
                parent: nil,
                ruleID: rootRuleID,
                enterPosition: -1,
                anchorPosition: -1,
                beginRuleCapturedEOL: false,
                endRule: nil,
                nameScopes: scopes,
                contentNameScopes: scopes
            )
        }

        var sink = TokenSink()
        let finalStack = try tokenizeString(
            subject,
            isFirstLine: isFirstLine,
            linePosition: 0,
            stack: stack,
            sink: &sink,
            checkWhileConditions: true
        )
        return LineTokenization(
            tokens: sink.result(stack: finalStack, lineLength: bytes.count),
            state: finalStack
        )
    }

    /// Tokenizes a line, or the part of it that a capture retokenizes,
    /// starting at a position.
    ///
    /// The loop stops when no rule matches, and also when a match neither
    /// advances nor changes the open regions, because the same match would
    /// repeat forever.
    ///
    /// - Parameters:
    ///   - line: The text to search, ending with the appended newline.
    ///   - isFirstLine: Whether `\A` may match.
    ///   - linePosition: The UTF-8 offset to start at.
    ///   - stack: The open regions.
    ///   - sink: Collects the tokens.
    ///   - checkWhileConditions: Whether open `begin`/`while` regions must
    ///     first confirm that they continue on this line.
    ///   - retokenizing: The captures being tokenized again around this
    ///     call, which must not repeat.
    /// - Returns: The open regions at the end.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    private func tokenizeString(
        _ line: ScannerSubject,
        isFirstLine: Bool,
        linePosition: Int,
        stack: StateStack,
        sink: inout TokenSink,
        checkWhileConditions: Bool,
        retokenizing: [CaptureKey] = []
    ) throws(TextMateError) -> StateStack {
        let lineLength = line.bytes.count
        var isFirstLine = isFirstLine
        var linePosition = linePosition
        var stack = stack
        var anchorPosition = -1

        if checkWhileConditions {
            let result = try self.checkWhileConditions(
                line,
                isFirstLine: isFirstLine,
                linePosition: linePosition,
                stack: stack,
                sink: &sink
            )
            stack = result.stack
            linePosition = result.linePosition
            isFirstLine = result.isFirstLine
            anchorPosition = result.anchorPosition
        }

        while true {
            guard
                let match = try matchRuleOrInjections(
                    line,
                    isFirstLine: isFirstLine,
                    linePosition: linePosition,
                    stack: stack,
                    anchorPosition: anchorPosition
                )
            else {
                sink.produce(stack.contentNameScopes, end: lineLength)
                return stack
            }

            let captures = match.captures
            let hasAdvanced = captures[0].end > linePosition

            if match.ruleID == Rule.endRuleID {
                let poppedRule = rule(stack.ruleID)
                sink.produce(stack.contentNameScopes, end: captures[0].start)
                stack = stack.replacingContentNameScopes(stack.nameScopes)
                try handleCaptures(
                    line,
                    retokenizing: retokenizing,
                    isFirstLine: isFirstLine,
                    stack: stack,
                    sink: &sink,
                    rules: poppedRule.closingCaptures,
                    captures: captures
                )
                sink.produce(stack.contentNameScopes, end: captures[0].end)

                let popped = stack
                stack = stack.safelyPopped
                anchorPosition = popped.anchorPosition

                if !hasAdvanced, popped.enterPosition == linePosition {
                    stack = popped
                    sink.produce(stack.contentNameScopes, end: lineLength)
                    return stack
                }
            } else {
                let matchedRule = rule(match.ruleID)
                sink.produce(stack.contentNameScopes, end: captures[0].start)

                let beforePush = stack
                let scopeName = matchedRule.name?.resolve(in: line.bytes, captures: captures)
                let nameScopes = stack.contentNameScopes.pushing(scopeName)
                stack = stack.pushing(
                    ruleID: match.ruleID,
                    enterPosition: linePosition,
                    anchorPosition: anchorPosition,
                    beginRuleCapturedEOL: captures[0].end == lineLength,
                    endRule: nil,
                    nameScopes: nameScopes,
                    contentNameScopes: nameScopes
                )

                switch matchedRule.kind {
                case .beginEnd, .beginWhile:
                    try handleCaptures(
                        line,
                        retokenizing: retokenizing,
                        isFirstLine: isFirstLine,
                        stack: stack,
                        sink: &sink,
                        rules: matchedRule.captures,
                        captures: captures
                    )
                    sink.produce(stack.contentNameScopes, end: captures[0].end)
                    anchorPosition = captures[0].end

                    let contentName = matchedRule.contentName?.resolve(
                        in: line.bytes,
                        captures: captures
                    )
                    stack = stack.replacingContentNameScopes(nameScopes.pushing(contentName))
                    if let closing = matchedRule.closingPattern, closing.hasBackReferences {
                        stack = stack.replacingEndRule(
                            closing.resolvingBackReferences(in: line.bytes, captures: captures)
                        )
                    }

                    if !hasAdvanced, beforePush.hasSameRule(as: stack) {
                        stack = stack.safelyPopped
                        sink.produce(stack.contentNameScopes, end: lineLength)
                        return stack
                    }
                case .match, .includeOnly, .capture:
                    try handleCaptures(
                        line,
                        retokenizing: retokenizing,
                        isFirstLine: isFirstLine,
                        stack: stack,
                        sink: &sink,
                        rules: matchedRule.captures,
                        captures: captures
                    )
                    sink.produce(stack.contentNameScopes, end: captures[0].end)
                    stack = stack.safelyPopped

                    if !hasAdvanced {
                        stack = stack.safelyPopped
                        sink.produce(stack.contentNameScopes, end: lineLength)
                        return stack
                    }
                }
            }

            if captures[0].end > linePosition {
                linePosition = captures[0].end
                isFirstLine = false
            }
        }
    }

    /// Confirms that each open `begin`/`while` region continues on a line,
    /// outermost first, and closes the first one whose `while` fails along
    /// with everything inside it.
    ///
    /// - Parameters:
    ///   - line: The line to search.
    ///   - isFirstLine: Whether `\A` may match.
    ///   - linePosition: The UTF-8 offset to start at.
    ///   - stack: The open regions.
    ///   - sink: Collects the tokens of the `while` matches.
    /// - Returns: The regions that stay open and where tokenizing continues.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    private func checkWhileConditions(
        _ line: ScannerSubject,
        isFirstLine: Bool,
        linePosition: Int,
        stack: StateStack,
        sink: inout TokenSink
    ) throws(TextMateError) -> (
        stack: StateStack,
        linePosition: Int,
        isFirstLine: Bool,
        anchorPosition: Int
    ) {
        var anchorPosition = stack.beginRuleCapturedEOL ? 0 : -1
        var isFirstLine = isFirstLine
        var linePosition = linePosition
        var stack = stack

        var whileStates: [StateStack] = []
        var node: StateStack? = stack
        while let current = node {
            if rule(current.ruleID).kind == .beginWhile {
                whileStates.append(current)
            }
            node = current.parent
        }

        while let whileState = whileStates.popLast() {
            let whileRule = rule(whileState.ruleID)
            let scanner = try whileScanner(
                for: whileRule,
                whilePattern: whileState.endRule,
                allowA: isFirstLine,
                allowG: linePosition == anchorPosition
            )
            guard let match = scanner.findNextMatch(in: line, from: linePosition),
                match.ruleID == Rule.whileRuleID
            else {
                stack = whileState.safelyPopped
                break
            }
            let captures = match.captures
            sink.produce(whileState.contentNameScopes, end: captures[0].start)
            try handleCaptures(
                line,
                isFirstLine: isFirstLine,
                stack: whileState,
                sink: &sink,
                rules: whileRule.closingCaptures,
                captures: captures
            )
            sink.produce(whileState.contentNameScopes, end: captures[0].end)
            anchorPosition = captures[0].end
            if captures[0].end > linePosition {
                linePosition = captures[0].end
                isFirstLine = false
            }
        }
        return (stack, linePosition, isFirstLine, anchorPosition)
    }

    /// Finds the next match among the innermost region's patterns and the
    /// injections that apply there.
    ///
    /// An injection wins when it matches earlier, or at the same place when
    /// its selector asked to go before the grammar's own rules.
    ///
    /// - Parameters:
    ///   - line: The line to search.
    ///   - isFirstLine: Whether `\A` may match.
    ///   - linePosition: The UTF-8 offset to start at.
    ///   - stack: The open regions.
    ///   - anchorPosition: Where `\G` may match.
    /// - Returns: The winning rule and its captures, or `nil`.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    private func matchRuleOrInjections(
        _ line: ScannerSubject,
        isFirstLine: Bool,
        linePosition: Int,
        stack: StateStack,
        anchorPosition: Int
    ) throws(TextMateError) -> (ruleID: Int, captures: [CaptureRange])? {
        let allowG = linePosition == anchorPosition
        let ruleMatch = try scanner(
            for: rule(stack.ruleID),
            endPattern: stack.endRule,
            allowA: isFirstLine,
            allowG: allowG
        ).findNextMatch(in: line, from: linePosition)

        guard !injections.isEmpty else {
            return ruleMatch
        }

        let scopes = stack.contentNameScopes.scopeNames
        var best: (ruleID: Int, captures: [CaptureRange], priority: Int)?
        for injection in injections where injection.selector.matches(scopes) {
            let candidate = try scanner(
                for: rule(injection.ruleID),
                endPattern: nil,
                allowA: isFirstLine,
                allowG: allowG
            ).findNextMatch(in: line, from: linePosition)
            guard let candidate else {
                continue
            }
            let start = candidate.captures[0].start
            if let best, start >= best.captures[0].start {
                continue
            }
            best = (candidate.ruleID, candidate.captures, injection.priority)
            if start == linePosition {
                break
            }
        }

        guard let best else {
            return ruleMatch
        }
        guard let ruleMatch else {
            return (best.ruleID, best.captures)
        }
        let injectionStart = best.captures[0].start
        let ruleStart = ruleMatch.captures[0].start
        if injectionStart < ruleStart || (best.priority == -1 && injectionStart == ruleStart) {
            return (best.ruleID, best.captures)
        }
        return ruleMatch
    }

    /// Emits the tokens of a match's capture groups.
    ///
    /// Groups nest by position, so a group that ends before the next one
    /// starts closes first. A group whose rule has its own patterns
    /// tokenizes its text again inside the group's scopes.
    ///
    /// - Parameters:
    ///   - line: The text the match was found in.
    ///   - retokenizing: The captures being tokenized again around this
    ///     call. A capture already among them is not tokenized again, because
    ///     a capture that includes its own rule would repeat forever on the
    ///     same text, where vscode-textmate 9.4.0 overflows its stack
    ///     (2026-12-02).
    ///   - isFirstLine: Whether `\A` may match.
    ///   - stack: The open regions, including the matched rule.
    ///   - sink: Collects the tokens.
    ///   - rules: The capture rules by ascending group.
    ///   - captures: The match and its groups.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    private func handleCaptures(
        _ line: ScannerSubject,
        retokenizing: [CaptureKey] = [],
        isFirstLine: Bool,
        stack: StateStack,
        sink: inout TokenSink,
        rules: [(group: Int, rule: Rule)],
        captures: [CaptureRange]
    ) throws(TextMateError) {
        guard !rules.isEmpty else {
            return
        }
        let maxEnd = captures[0].end
        var open: [(scopes: ScopeStack, end: Int)] = []

        for (group, captureRule) in rules {
            guard group < captures.count else {
                break
            }
            let capture = captures[group]
            if capture.length == 0 {
                continue
            }
            if capture.start > maxEnd {
                break
            }

            while let last = open.last, last.end <= capture.start {
                sink.produce(last.scopes, end: last.end)
                open.removeLast()
            }
            sink.produce(open.last?.scopes ?? stack.contentNameScopes, end: capture.start)

            let key = CaptureKey(
                ruleID: captureRule.retokenizeRuleID,
                start: capture.start,
                end: capture.end
            )
            if captureRule.retokenizeRuleID != 0, !retokenizing.contains(key) {
                let name = captureRule.name?.resolve(in: line.bytes, captures: captures)
                let nameScopes = stack.contentNameScopes.pushing(name)
                let contentName = captureRule.contentName?.resolve(
                    in: line.bytes,
                    captures: captures
                )
                let capturedStack = stack.pushing(
                    ruleID: captureRule.retokenizeRuleID,
                    enterPosition: capture.start,
                    anchorPosition: -1,
                    beginRuleCapturedEOL: false,
                    endRule: nil,
                    nameScopes: nameScopes,
                    contentNameScopes: nameScopes.pushing(contentName)
                )
                _ = try tokenizeString(
                    ScannerSubject(bytes: Array(line.bytes[0..<capture.end])),
                    isFirstLine: isFirstLine && capture.start == 0,
                    linePosition: capture.start,
                    stack: capturedStack,
                    sink: &sink,
                    checkWhileConditions: false,
                    retokenizing: retokenizing + [key]
                )
                continue
            }

            if let name = captureRule.name?.resolve(in: line.bytes, captures: captures) {
                let base = open.last?.scopes ?? stack.contentNameScopes
                open.append((base.pushing(name), capture.end))
            }
        }

        while let last = open.popLast() {
            sink.produce(last.scopes, end: last.end)
        }
    }
}

/// Names a capture that is being tokenized again with its own patterns.
private struct CaptureKey: Equatable {
    /// Identifies the rule whose patterns tokenize the capture.
    let ruleID: Int

    /// Holds the UTF-8 offset where the capture starts.
    let start: Int

    /// Holds the UTF-8 offset where the capture ends.
    let end: Int
}

/// Collects a line's tokens as the tokenizer reaches each boundary.
private struct TokenSink {
    /// Holds the tokens emitted so far.
    private var tokens: [TextMateToken] = []

    /// Holds the offset where the next token starts.
    private var lastEnd = 0

    /// Emits a token from the previous boundary to `end`, unless the
    /// tokenizer already passed that offset.
    ///
    /// - Parameters:
    ///   - scopes: The scopes of the token.
    ///   - end: The UTF-8 offset where the token ends.
    mutating func produce(_ scopes: ScopeStack, end: Int) {
        guard lastEnd < end else {
            return
        }
        tokens.append(TextMateToken(start: lastEnd, end: end, scopes: scopes))
        lastEnd = end
    }

    /// Returns the line's tokens.
    ///
    /// A token that covers only the appended newline is dropped. A line
    /// that produced nothing else gets one token with the final scopes.
    ///
    /// - Parameters:
    ///   - stack: The open regions at the end of the line.
    ///   - lineLength: The line's length including the newline.
    /// - Returns: The tokens in order.
    func result(stack: StateStack, lineLength: Int) -> [TextMateToken] {
        var tokens = tokens
        if let last = tokens.last, last.start == lineLength - 1 {
            tokens.removeLast()
        }
        if tokens.isEmpty {
            tokens.append(
                TextMateToken(start: 0, end: lineLength, scopes: stack.contentNameScopes)
            )
        }
        return tokens
    }
}
