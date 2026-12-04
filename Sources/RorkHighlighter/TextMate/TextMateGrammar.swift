/// Holds a compiled TextMate grammar and tokenizes lines with it.
///
/// Rules compile once when the grammar is created. Regular expressions
/// compile on first use and are cached, so a grammar is cheap to create and
/// safe to share between threads.
final class TextMateGrammar: Sendable {
    /// Holds the grammar's root scope, such as `source.swift`.
    let scopeName: String

    /// Identifies the rule that holds the grammar's top-level patterns.
    let rootRuleID: Int

    /// Holds the injections that apply to documents of this grammar.
    let injections: [Injection]

    /// Holds compiled rules by identifier.
    private let rules: [Rule?]

    /// Holds the scanners compiled so far.
    private let scanners: LockedValue<ScannerCache>

    /// Compiles a grammar and the grammars it includes.
    ///
    /// - Parameters:
    ///   - scopeName: The root scope of the grammar to compile.
    ///   - provider: The source of the grammar and everything it includes.
    /// - Throws: ``TextMateError/unknownScope(_:)`` when the provider has no
    ///   grammar for `scopeName`.
    init(scopeName: String, provider: any GrammarProvider) throws(TextMateError) {
        guard let raw = try provider.grammar(forScope: scopeName) else {
            throw TextMateError.unknownScope(scopeName)
        }
        var compiler = RuleCompiler(provider: provider)
        let root = try compiler.compileRoot(raw)
        self.scopeName = scopeName
        rootRuleID = root.rootRuleID
        injections = root.injections
        rules = compiler.rules
        scanners = LockedValue(ScannerCache(ruleCount: compiler.rules.count))
    }

    /// Returns a compiled rule.
    ///
    /// - Parameter id: An identifier the compiler assigned.
    /// - Returns: The rule.
    func rule(_ id: Int) -> Rule {
        guard let rule = rules[id] else {
            preconditionFailure("Rule \(id) was referenced before it was compiled.")
        }
        return rule
    }

    /// Returns the scanner that finds the next match inside a rule.
    ///
    /// - Parameters:
    ///   - rule: The rule whose nested patterns are searched.
    ///   - endPattern: The rule's `end` pattern with back-references
    ///     resolved, or `nil` to use the pattern as written.
    ///   - allowA: Whether `\A` may match.
    ///   - allowG: Whether `\G` may match.
    /// - Returns: The compiled scanner.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    func scanner(
        for rule: Rule,
        endPattern: String?,
        allowA: Bool,
        allowG: Bool
    ) throws(TextMateError) -> CompiledScanner {
        let endHasBackReferences = rule.closingPattern?.hasBackReferences == true
        let resolvedEnd = rule.kind == .beginEnd && endHasBackReferences ? endPattern : nil
        let key = ScannerKey(ruleID: rule.id, isWhile: false, resolvedPattern: resolvedEnd)
        return try scanner(for: key, allowA: allowA, allowG: allowG) {
            patternSources(for: rule, resolvedEnd: resolvedEnd)
        }
    }

    /// Returns the scanner for a `begin`/`while` rule's `while` pattern.
    ///
    /// - Parameters:
    ///   - rule: The `begin`/`while` rule.
    ///   - whilePattern: The pattern with back-references resolved, or `nil`
    ///     when the region recorded none.
    ///   - allowA: Whether `\A` may match.
    ///   - allowG: Whether `\G` may match.
    /// - Returns: The compiled scanner.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when the
    ///   pattern does not compile.
    func whileScanner(
        for rule: Rule,
        whilePattern: String?,
        allowA: Bool,
        allowG: Bool
    ) throws(TextMateError) -> CompiledScanner {
        guard let closing = rule.closingPattern else {
            preconditionFailure("Rule \(rule.id) has no while pattern.")
        }
        let resolved = closing.hasBackReferences ? whilePattern ?? "" : nil
        let key = ScannerKey(ruleID: rule.id, isWhile: true, resolvedPattern: resolved)
        return try scanner(for: key, allowA: allowA, allowG: allowG) {
            [resolved.map { closing.replacingSource(with: $0) } ?? closing]
        }
    }

    /// Looks up or compiles the scanner for one pattern list and anchor
    /// situation.
    ///
    /// - Parameters:
    ///   - key: The pattern list's cache key.
    ///   - allowA: Whether `\A` may match.
    ///   - allowG: Whether `\G` may match.
    ///   - makeSources: Builds the pattern list on first use.
    /// - Returns: The compiled scanner.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    private func scanner(
        for key: ScannerKey,
        allowA: Bool,
        allowG: Bool,
        makeSources: () -> [RegexSource]
    ) throws(TextMateError) -> CompiledScanner {
        try scanners.withLock { (cache) throws(TextMateError) -> CompiledScanner in
            var entry = cache.entry(for: key) ?? PatternList(sources: makeSources())
            let slot = entry.slot(allowA: allowA, allowG: allowG)
            if let scanner = entry.scanners[slot] {
                return scanner
            }
            let scanner = try CompiledScanner(
                sources: entry.sources.map {
                    $0.resolvingAnchors(allowA: allowA, allowG: allowG)
                },
                ruleIDs: entry.sources.map(\.ruleID)
            )
            entry.scanners[slot] = scanner
            cache.setEntry(entry, for: key)
            return scanner
        }
    }

    /// Lists the patterns searched inside a rule, in priority order.
    ///
    /// - Parameters:
    ///   - rule: The rule whose content is searched.
    ///   - resolvedEnd: The `end` pattern with back-references resolved.
    /// - Returns: The nested rules' patterns, with `end` first or last.
    private func patternSources(for rule: Rule, resolvedEnd: String?) -> [RegexSource] {
        var sources: [RegexSource] = []
        switch rule.kind {
        case .match:
            if let pattern = rule.pattern {
                sources.append(pattern)
            }
        case .includeOnly, .beginWhile:
            var path: Set<Int> = [rule.id]
            collectPatterns(of: rule.patterns, into: &sources, path: &path)
        case .beginEnd:
            var path: Set<Int> = [rule.id]
            collectPatterns(of: rule.patterns, into: &sources, path: &path)
            if var end = rule.closingPattern {
                if let resolvedEnd {
                    end = end.replacingSource(with: resolvedEnd)
                }
                if rule.applyEndPatternLast {
                    sources.append(end)
                } else {
                    sources.insert(end, at: 0)
                }
            }
        case .capture:
            preconditionFailure("Capture rule \(rule.id) has no patterns to search.")
        }
        return sources
    }

    /// Appends the patterns that start each nested rule.
    ///
    /// An include-only rule contributes its own nested rules. A rule that
    /// includes itself through other include-only rules is skipped on the
    /// second visit, where the reference engine would recurse forever.
    ///
    /// - Parameters:
    ///   - ruleIDs: The nested rules in priority order.
    ///   - sources: The list to append to.
    ///   - path: The include-only rules being expanded.
    private func collectPatterns(
        of ruleIDs: [Int],
        into sources: inout [RegexSource],
        path: inout Set<Int>
    ) {
        for id in ruleIDs {
            let nested = rule(id)
            switch nested.kind {
            case .match, .beginEnd, .beginWhile:
                if let pattern = nested.pattern {
                    sources.append(pattern)
                }
            case .includeOnly:
                guard path.insert(id).inserted else {
                    continue
                }
                collectPatterns(of: nested.patterns, into: &sources, path: &path)
                path.remove(id)
            case .capture:
                continue
            }
        }
    }
}

/// Names one list of patterns in the scanner cache.
///
/// Keys compare resolved patterns by their UTF-8 bytes. Swift's string
/// equality treats canonically equivalent text as equal, but `é` and `e`
/// with a combining accent compile to patterns that match different input.
private struct ScannerKey: Hashable {
    /// Identifies the rule the patterns belong to.
    let ruleID: Int

    /// Records whether the list is a `while` check rather than the rule's
    /// content.
    let isWhile: Bool

    /// Holds the `end` or `while` pattern with back-references resolved, or
    /// `nil` when the pattern has none.
    let resolvedPattern: String?

    /// Holds the resolved pattern's UTF-8 bytes, which equality and hashing
    /// use.
    private let resolvedBytes: [UInt8]?

    /// Creates a key.
    ///
    /// - Parameters:
    ///   - ruleID: The rule the patterns belong to.
    ///   - isWhile: Whether the list is a `while` check.
    ///   - resolvedPattern: The resolved `end` or `while` pattern, if any.
    init(ruleID: Int, isWhile: Bool, resolvedPattern: String?) {
        self.ruleID = ruleID
        self.isWhile = isWhile
        self.resolvedPattern = resolvedPattern
        self.resolvedBytes = resolvedPattern.map { Array($0.utf8) }
    }

    /// Compares two keys by rule, kind, and the resolved pattern's bytes.
    ///
    /// - Parameters:
    ///   - lhs: A key.
    ///   - rhs: Another key.
    /// - Returns: `true` when both name the same pattern list.
    static func == (lhs: ScannerKey, rhs: ScannerKey) -> Bool {
        lhs.ruleID == rhs.ruleID && lhs.isWhile == rhs.isWhile
            && lhs.resolvedBytes == rhs.resolvedBytes
    }

    /// Hashes the rule, kind, and the resolved pattern's bytes.
    ///
    /// - Parameter hasher: The hasher to feed.
    func hash(into hasher: inout Hasher) {
        hasher.combine(ruleID)
        hasher.combine(isWhile)
        hasher.combine(resolvedBytes)
    }
}

/// Holds one list of patterns and its compiled scanners.
private struct PatternList {
    /// Holds the patterns in priority order.
    let sources: [RegexSource]

    /// Records whether any pattern uses `\A` or `\G`, which makes the
    /// compiled form depend on where the search starts.
    let hasAnchors: Bool

    /// Holds a scanner for each anchor situation, or one shared scanner when
    /// the patterns have no anchors.
    var scanners: [CompiledScanner?]

    /// Creates a list with no scanners compiled yet.
    ///
    /// - Parameter sources: The patterns in priority order.
    init(sources: [RegexSource]) {
        self.sources = sources
        hasAnchors = sources.contains(where: \.hasAnchor)
        scanners = Array(repeating: nil, count: hasAnchors ? 4 : 1)
    }

    /// Returns the scanner slot for an anchor situation.
    ///
    /// - Parameters:
    ///   - allowA: Whether `\A` may match.
    ///   - allowG: Whether `\G` may match.
    /// - Returns: An index into ``scanners``.
    func slot(allowA: Bool, allowG: Bool) -> Int {
        guard hasAnchors else {
            return 0
        }
        return (allowA ? 2 : 0) + (allowG ? 1 : 0)
    }
}

/// Stores pattern lists by rule, with resolved back-references kept apart
/// because each distinct `end` text needs its own scanner.
private struct ScannerCache {
    /// Holds each rule's content patterns as written.
    var content: [PatternList?]

    /// Holds each `begin`/`while` rule's `while` pattern as written.
    var whileChecks: [PatternList?]

    /// Holds pattern lists whose `end` or `while` pattern was resolved.
    var resolved: [ScannerKey: PatternList] = [:]

    /// Bounds the resolved lists, whose number grows with every distinct
    /// delimiter a long-lived grammar sees, such as heredoc markers.
    static let resolvedLimit = 256

    /// Creates an empty cache.
    ///
    /// - Parameter ruleCount: The number of rule identifiers.
    init(ruleCount: Int) {
        content = Array(repeating: nil, count: ruleCount)
        whileChecks = Array(repeating: nil, count: ruleCount)
    }

    /// Returns the stored list for a key.
    ///
    /// - Parameter key: The pattern list's key.
    /// - Returns: The list, or `nil` when none is stored.
    func entry(for key: ScannerKey) -> PatternList? {
        if key.resolvedPattern != nil {
            return resolved[key]
        }
        return key.isWhile ? whileChecks[key.ruleID] : content[key.ruleID]
    }

    /// Stores a list.
    ///
    /// - Parameters:
    ///   - entry: The list to store.
    ///   - key: The pattern list's key.
    mutating func setEntry(_ entry: PatternList, for key: ScannerKey) {
        if key.resolvedPattern != nil {
            if resolved[key] == nil, resolved.count >= Self.resolvedLimit {
                resolved.removeAll(keepingCapacity: true)
            }
            resolved[key] = entry
        } else if key.isWhile {
            whileChecks[key.ruleID] = entry
        } else {
            content[key.ruleID] = entry
        }
    }
}
