/// Holds a document's text with the highlight spans of each line, and
/// tokenizes again only the lines an edit can change.
///
/// A line's tokens depend only on its text and on the state the previous
/// line ended in. After an edit the document tokenizes from the first edited
/// line until a line after the edit ends in the same state as before, and
/// keeps every later line as it was.
struct TextMateDocument: Sendable {
    /// Holds the highlight spans of one line and the state after it.
    struct Line: Sendable {
        /// Holds the line's length in UTF-8 bytes, including its line break.
        let utf8Length: Int

        /// Holds the line's length in UTF-16 code units, including its line
        /// break.
        let utf16Length: Int

        /// Holds the line's named spans in order, with offsets from the
        /// start of the line.
        let spans: [Span]

        /// Holds the state the next line starts from.
        let state: StateStack

        /// Records whether the line ends in a carriage return with no line
        /// feed after it, which appended text could still join to a line
        /// feed.
        let endsInLoneCarriageReturn: Bool
    }

    /// Names one run of a line in UTF-16 code units.
    struct Span: Sendable, Equatable {
        /// Holds the highlight name's components.
        let name: [String]

        /// Holds the offset where the span starts.
        let start: Int

        /// Holds the offset where the span ends.
        let end: Int
    }

    /// Holds the grammar that tokenizes the text.
    let grammar: TextMateGrammar

    /// Holds the map from scopes to highlight names.
    let scopeMap: HighlightScopeMap

    /// Holds the document's text.
    private(set) var text: String

    /// Holds the document's length in UTF-16 code units.
    private(set) var utf16Length: Int

    /// Holds every line in order.
    ///
    /// A document always has at least one line, and its last line has no
    /// line break.
    private(set) var lines: [Line]

    /// Tokenizes a whole document.
    ///
    /// - Parameters:
    ///   - text: The document's text.
    ///   - grammar: The grammar of the document's language.
    ///   - scopeMap: The map from scopes to highlight names.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern the text reaches does not compile.
    init(
        text: String,
        grammar: TextMateGrammar,
        scopeMap: HighlightScopeMap = .standard
    ) throws(TextMateError) {
        var tokenizer = LineTokenizer(
            grammar: grammar,
            scopeMap: scopeMap,
            bytes: Array(text.utf8),
            position: 0,
            state: nil
        )
        var lines: [Line] = []
        while let line = try tokenizer.next() {
            lines.append(line)
        }
        self.grammar = grammar
        self.scopeMap = scopeMap
        self.text = text
        self.utf16Length = text.utf16.count
        self.lines = lines
    }

    /// Holds every span with offsets from the start of the document.
    var highlights: [HighlightSpan] {
        var highlights: [HighlightSpan] = []
        highlights.reserveCapacity(lines.reduce(0) { $0 + $1.spans.count })
        var lineStart = 0
        for line in lines {
            for span in line.spans {
                highlights.append(
                    HighlightSpan(
                        scopeComponents: span.name,
                        range: UTF16Range(
                            validatedLocation: lineStart + span.start,
                            validatedLength: span.end - span.start
                        )
                    )
                )
            }
            lineStart += line.utf16Length
        }
        return highlights
    }

    /// Holds the length of the leading text whose highlights cannot change
    /// when text is appended.
    ///
    /// Appending text changes only the last line, and the line before it
    /// when that line ends in a lone carriage return that an appended line
    /// feed would join. Every line before those is settled.
    var stableUTF16Length: Int {
        var unsettled = lines.last?.utf16Length ?? 0
        if lines.count > 1, lines[lines.count - 2].endsInLoneCarriageReturn {
            unsettled += lines[lines.count - 2].utf16Length
        }
        return utf16Length - unsettled
    }

    /// Replaces a range of the text and tokenizes the lines it can change.
    ///
    /// Tokenizing starts at the line that holds the range, or at the line
    /// before when that line ends in a lone carriage return, because a line
    /// feed after it would join both into one line break. Once it passes
    /// the replacement, each line's text matches a line of the previous text,
    /// and tokenizing stops at the first such line that ends in the same state
    /// as before.
    ///
    /// - Parameters:
    ///   - range: The range to replace, which lies within the text.
    ///   - utf16Range: The same range in UTF-16 code units.
    ///   - replacement: The text that replaces the range.
    /// - Returns: The UTF-16 range of the updated text whose lines were
    ///   tokenized again, which covers every span that changed.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern the text reaches does not compile. The document keeps its
    ///   previous text and spans in that case.
    mutating func replace(
        _ range: Range<String.Index>,
        utf16Range: UTF16Range,
        with replacement: String
    ) throws(TextMateError) -> UTF16Range {
        var first = lineContaining(utf16Offset: utf16Range.location)
        let last = lineContaining(utf16Offset: utf16Range.upperBound)
        var updatedText = text
        updatedText.replaceSubrange(range, with: replacement)
        let replacementEnd = utf16Range.location + replacement.utf16.count
        let bytes = Array(updatedText.utf8)
        if first.index > 0, bytes[first.utf8Start - 1] == UInt8(ascii: "\r") {
            let previous = lines[first.index - 1]
            first = (
                first.index - 1,
                first.utf16Start - previous.utf16Length,
                first.utf8Start - previous.utf8Length
            )
        }

        var tokenizer = LineTokenizer(
            grammar: grammar,
            scopeMap: scopeMap,
            bytes: bytes,
            position: first.utf8Start,
            state: first.index > 0 ? lines[first.index - 1].state : nil
        )
        var newLines: [Line] = []
        var lineStart = first.utf16Start
        var matchingOldIndex: Int?
        var keptIndex = lines.endIndex
        while let line = try tokenizer.next() {
            newLines.append(line)
            lineStart += line.utf16Length
            if let index = matchingOldIndex {
                matchingOldIndex = index + 1
            } else if replacementEnd < lineStart {
                matchingOldIndex = last.index
            } else if replacementEnd == lineStart, !tokenizer.isAtEnd, last.index > 0,
                last.utf16Start == utf16Range.upperBound
            {
                matchingOldIndex = last.index - 1
            }
            if let index = matchingOldIndex,
                index + 1 < lines.endIndex,
                line.state.isEquivalent(to: lines[index].state)
            {
                keptIndex = index + 1
                break
            }
        }

        lines.replaceSubrange(first.index..<keptIndex, with: newLines)
        text = updatedText
        utf16Length = updatedText.utf16.count
        return UTF16Range(location: first.utf16Start, length: lineStart - first.utf16Start)
    }

    /// Finds the line that holds a UTF-16 offset.
    ///
    /// The end of the text belongs to the last line.
    ///
    /// - Parameter utf16Offset: The offset to find.
    /// - Returns: The line's index and the offsets where it starts.
    private func lineContaining(
        utf16Offset: Int
    ) -> (index: Int, utf16Start: Int, utf8Start: Int) {
        var utf16Start = 0
        var utf8Start = 0
        for index in lines.indices.dropLast() {
            let line = lines[index]
            if utf16Offset < utf16Start + line.utf16Length {
                return (index, utf16Start, utf8Start)
            }
            utf16Start += line.utf16Length
            utf8Start += line.utf8Length
        }
        return (lines.count - 1, utf16Start, utf8Start)
    }
}

/// Tokenizes the lines of a text one at a time and names their tokens.
private struct LineTokenizer {
    /// Holds the grammar that tokenizes the lines.
    let grammar: TextMateGrammar

    /// Holds the map from scopes to highlight names.
    let scopeMap: HighlightScopeMap

    /// Holds the text's UTF-8 bytes.
    let bytes: [UInt8]

    /// Holds the offset where the next line starts.
    var position: Int

    /// Holds the state the next line starts from.
    var state: StateStack?

    /// Records whether the last line has been tokenized.
    private var isFinished = false

    /// Reports whether the last line has been tokenized, so that the line
    /// before ended at the end of the text rather than at a line break.
    var isAtEnd: Bool {
        isFinished
    }

    /// Holds the scope resolutions and names found so far.
    private var names = HighlightScopeMap.Cache()

    /// Creates a tokenizer that starts at a line.
    ///
    /// - Parameters:
    ///   - grammar: The grammar that tokenizes the lines.
    ///   - scopeMap: The map from scopes to highlight names.
    ///   - bytes: The text's UTF-8 bytes.
    ///   - position: The offset where the first line to tokenize starts.
    ///   - state: The state that line starts from, or `nil` at the start of
    ///     the text.
    init(
        grammar: TextMateGrammar,
        scopeMap: HighlightScopeMap,
        bytes: [UInt8],
        position: Int,
        state: StateStack?
    ) {
        self.grammar = grammar
        self.scopeMap = scopeMap
        self.bytes = bytes
        self.position = position
        self.state = state
    }

    /// Tokenizes the next line.
    ///
    /// Lines end where TextKit ends them, which is after a line feed, a
    /// carriage return, the pair of both, U+0085, U+2028 or U+2029
    /// (`NSString.lineRange(for:)`, 2026-12-02). The line break itself is
    /// left out of tokenizing.
    ///
    /// - Returns: The line, or `nil` after the last line.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern the line reaches does not compile.
    mutating func next() throws(TextMateError) -> TextMateDocument.Line? {
        guard !isFinished else {
            return nil
        }
        let start = position
        let lineBreak = Self.lineBreak(in: bytes, from: start)
        let contentEnd = lineBreak?.start ?? bytes.endIndex
        let end = lineBreak?.end ?? bytes.endIndex
        isFinished = lineBreak == nil

        let content = Array(bytes[start..<contentEnd])
        let tokenization = try grammar.tokenizeLine(utf8: content, after: state)
        state = tokenization.state
        position = end

        var spans: [TextMateDocument.Span] = []
        var cursor = UTF16Cursor(bytes: content)
        var previousScopes: ScopeStack?
        var previousName: [String]?
        for token in tokenization.tokens {
            let tokenStart = min(token.start, content.count)
            let tokenEnd = min(token.end, content.count)
            guard tokenStart < tokenEnd else {
                continue
            }
            let name: [String]?
            if token.scopes === previousScopes {
                name = previousName
            } else {
                name = scopeMap.name(for: token.scopes, cache: &names)
                previousScopes = token.scopes
                previousName = name
            }
            guard let name else {
                continue
            }
            let spanStart = cursor.utf16Offset(atUTF8Offset: tokenStart)
            let spanEnd = cursor.utf16Offset(atUTF8Offset: tokenEnd)
            if let last = spans.last, last.end == spanStart, last.name == name {
                spans[spans.count - 1] = TextMateDocument.Span(
                    name: name,
                    start: last.start,
                    end: spanEnd
                )
            } else {
                spans.append(TextMateDocument.Span(name: name, start: spanStart, end: spanEnd))
            }
        }

        return TextMateDocument.Line(
            utf8Length: end - start,
            utf16Length: UTF16Cursor.utf16Count(of: bytes[start..<end]),
            spans: spans,
            state: tokenization.state,
            endsInLoneCarriageReturn: end - contentEnd == 1
                && bytes[contentEnd] == UInt8(ascii: "\r")
        )
    }

    /// Finds the first line break at or after an offset.
    ///
    /// - Parameters:
    ///   - bytes: The text's UTF-8 bytes.
    ///   - start: The offset to search from.
    /// - Returns: The offsets where the line break starts and ends, or `nil`
    ///   when the text has none.
    static func lineBreak(in bytes: [UInt8], from start: Int) -> (start: Int, end: Int)? {
        var index = start
        while index < bytes.endIndex {
            switch bytes[index] {
            case UInt8(ascii: "\n"):
                return (index, index + 1)
            case UInt8(ascii: "\r"):
                let isPair = index + 1 < bytes.endIndex && bytes[index + 1] == UInt8(ascii: "\n")
                return (index, index + (isPair ? 2 : 1))
            case 0xC2 where index + 1 < bytes.endIndex && bytes[index + 1] == 0x85:
                return (index, index + 2)
            case 0xE2
            where index + 2 < bytes.endIndex && bytes[index + 1] == 0x80
                && (bytes[index + 2] == 0xA8 || bytes[index + 2] == 0xA9):
                return (index, index + 3)
            default:
                index += 1
            }
        }
        return nil
    }
}

/// Converts increasing UTF-8 offsets within a line to UTF-16 offsets.
private struct UTF16Cursor {
    /// Holds the line's UTF-8 bytes.
    let bytes: [UInt8]

    /// Holds the UTF-8 offset reached so far.
    private var utf8Offset = 0

    /// Holds the UTF-16 offset of ``utf8Offset``.
    private var utf16Offset = 0

    /// Creates a cursor at the start of a line.
    ///
    /// - Parameter bytes: The line's UTF-8 bytes.
    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Advances to a UTF-8 offset at or after the previous one.
    ///
    /// - Parameter target: The UTF-8 offset, which starts a scalar.
    /// - Returns: The UTF-16 offset of the same position.
    mutating func utf16Offset(atUTF8Offset target: Int) -> Int {
        utf16Offset += Self.utf16Count(of: bytes[utf8Offset..<target])
        utf8Offset = target
        return utf16Offset
    }

    /// Counts the UTF-16 code units of whole scalars given as UTF-8.
    ///
    /// Every byte that starts a scalar adds one unit, and a four-byte scalar
    /// adds a second unit for its surrogate pair.
    ///
    /// - Parameter bytes: The UTF-8 bytes of whole scalars.
    /// - Returns: The number of UTF-16 code units.
    static func utf16Count(of bytes: ArraySlice<UInt8>) -> Int {
        var count = 0
        for byte in bytes where byte & 0xC0 != 0x80 {
            count += byte >= 0xF0 ? 2 : 1
        }
        return count
    }
}
