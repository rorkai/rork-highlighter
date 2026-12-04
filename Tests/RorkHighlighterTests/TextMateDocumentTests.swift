import Foundation
import Testing

@testable import RorkHighlighter

/// Verifies that documents name tokens with highlight names, convert offsets
/// to UTF-16, and tokenize again after edits to the same result as a fresh
/// document.
@Suite
struct TextMateDocumentTests {
    /// Confirms that the longest matching rule decides, that unknown scopes
    /// inherit, and that a stop leaves the token unnamed.
    @Test
    func resolvesScopesByLongestPrefix() {
        let map = HighlightScopeMap(
            rules: [
                "string": .name(["string"]),
                "string.regexp": .name(["string", "regexp"]),
                "punctuation.definition": .inherit,
                "meta.embedded": .stop,
            ]
        )
        var cache = HighlightScopeMap.Cache()

        #expect(map.resolution(for: "string.regexp.js") == .name(["string", "regexp"]))
        #expect(map.resolution(for: "string.quoted.double.js") == .name(["string"]))
        #expect(map.resolution(for: "stringy") == .inherit)
        #expect(map.resolution(for: "meta.function.js") == .inherit)

        let quote = ScopeStack(parent: nil, scopeName: "source.js")
            .pushing("string.quoted.double.js punctuation.definition.string.begin.js")
        #expect(map.name(for: quote, cache: &cache) == ["string"])

        let embedded = ScopeStack(parent: nil, scopeName: "text.html.markdown")
            .pushing("string.quoted.fenced meta.embedded.block.js source.js variable.other.js")
        #expect(map.name(for: embedded, cache: &cache) == nil)
    }

    /// Confirms that spans carry highlight names and UTF-16 offsets, merge
    /// when neighbors share a name, and skip text that has no name.
    ///
    /// - Throws: An error when the bundled pack cannot be read.
    @Test
    func namesTokensWithUTF16Offsets() throws {
        let grammar = try #require(
            try TextMateGrammarPack.bundled.get().grammar(forLanguage: "swift"))
        let text = "let 🙂 = \"é\" // ok\r\nreturn 1"
        let document = try TextMateDocument(text: text, grammar: grammar)

        let spans = document.highlights.map { span in
            let start = text.utf16.index(text.utf16.startIndex, offsetBy: span.range.location)
            let end = text.utf16.index(start, offsetBy: span.range.length)
            return "\(span.scope) \(String(text.utf16[start..<end]) ?? "")"
        }
        #expect(
            spans == [
                "keyword let",
                "operator =",
                "string \"é\"",
                "comment // ok",
                "keyword return",
                "number 1",
            ]
        )
        #expect(document.lines.map(\.utf16Length) == [20, 8])
        #expect(document.stableUTF16Length == 20)
        #expect(document.utf16Length == text.utf16.count)
    }

    /// Lists the line breaks TextKit ends a line at.
    static let lineBreaks = ["\n", "\r", "\r\n", "\u{85}", "\u{2028}", "\u{2029}"]

    /// Confirms that every line break TextKit shows ends a line comment.
    ///
    /// - Parameter lineBreak: The line break between the comment and code.
    /// - Throws: An error when the bundled pack cannot be read.
    @Test(arguments: lineBreaks)
    func endsLinesWhereTextKitDoes(_ lineBreak: String) throws {
        let grammar = try #require(
            try TextMateGrammarPack.bundled.get().grammar(forLanguage: "javascript"))
        let text = "// note\(lineBreak)const x = 1"
        let document = try TextMateDocument(text: text, grammar: grammar)

        let keyword = document.highlights.first { $0.scope == "keyword" }
        #expect(keyword?.range == UTF16Range(location: 7 + lineBreak.utf16.count, length: 5))
        #expect(document.lines.count == 2)
    }

    /// Confirms that states differing only in a region's name scopes or in
    /// whether its `begin` reached the end of the line are not equivalent.
    @Test
    func comparesEveryPartOfAState() {
        let root = ScopeStack(parent: nil, scopeName: "source.test")
        func state(name: String, content: String, capturedEOL: Bool) -> StateStack {
            StateStack(
                parent: nil,
                ruleID: 1,
                enterPosition: -1,
                anchorPosition: -1,
                beginRuleCapturedEOL: capturedEOL,
                endRule: nil,
                nameScopes: root.pushing(name),
                contentNameScopes: root.pushing(name).pushing(content)
            )
        }
        let base = state(name: "string.demo", content: "keyword.demo", capturedEOL: false)

        #expect(
            base.isEquivalent(
                to: state(name: "string.demo", content: "keyword.demo", capturedEOL: false)))
        #expect(
            !base.isEquivalent(
                to: state(name: "string.demo", content: "keyword.demo", capturedEOL: true)))
        #expect(
            !state(name: "string.demo keyword.demo", content: "x", capturedEOL: false)
                .isEquivalent(
                    to: state(name: "string.demo", content: "keyword.demo x", capturedEOL: false))
        )
    }

    /// Confirms that an edit leaves the same spans as tokenizing the edited
    /// text from scratch, and that the returned range covers every line whose
    /// spans changed.
    ///
    /// - Parameter edit: The document, the language, and the edit to apply.
    /// - Throws: An error when the bundled pack cannot be read.
    @Test(arguments: DocumentEdit.cases)
    func editsMatchFreshTokenizing(_ edit: DocumentEdit) throws {
        let grammar = try #require(
            try TextMateGrammarPack.bundled.get().grammar(forLanguage: edit.language)
        )
        var document = try TextMateDocument(text: edit.text, grammar: grammar)
        let before = document.highlights
        let utf16Range = UTF16Range(location: edit.location, length: edit.length)
        let utf16 = edit.text.utf16
        let lower = try #require(
            String.Index(
                utf16.index(utf16.startIndex, offsetBy: edit.location),
                within: edit.text.unicodeScalars
            )
        )
        let upper = try #require(
            String.Index(
                utf16.index(utf16.startIndex, offsetBy: utf16Range.upperBound),
                within: edit.text.unicodeScalars
            )
        )

        let tokenized = try document.replace(
            lower..<upper, utf16Range: utf16Range, with: edit.replacement)

        var expectedText = edit.text
        expectedText.replaceSubrange(lower..<upper, with: edit.replacement)
        let fresh = try TextMateDocument(text: expectedText, grammar: grammar)
        #expect(document.text == expectedText)
        #expect(document.utf16Length == expectedText.utf16.count)
        #expect(document.lines.map(\.spans) == fresh.lines.map(\.spans))
        #expect(document.lines.map(\.utf16Length) == fresh.lines.map(\.utf16Length))
        #expect(tokenized.location <= edit.location)
        #expect(tokenized.upperBound >= edit.location + edit.replacement.utf16.count)

        let delta = edit.replacement.utf16.count - edit.length
        let unchanged =
            before.filter { $0.range.upperBound <= tokenized.location }
            + before.filter { $0.range.location >= tokenized.upperBound - delta }.map {
                HighlightSpan(
                    scopeComponents: $0.scopeComponents,
                    range: UTF16Range(location: $0.range.location + delta, length: $0.range.length)
                )
            }
        let outside = fresh.highlights.filter {
            $0.range.upperBound <= tokenized.location || $0.range.location >= tokenized.upperBound
        }
        #expect(outside == unchanged)
        if let expected = edit.expectedTokenizedRange {
            #expect(tokenized == expected)
        }
    }
}

/// Describes one edit of a sample document.
struct DocumentEdit: Sendable, CustomTestStringConvertible {
    /// Holds the edits the tests apply.
    static let cases: [DocumentEdit] = [
        DocumentEdit(
            name: "typing inside a line",
            language: "swift",
            text: "let a = 1\nlet b = 2\nlet c = 3\n",
            location: 14,
            length: 0,
            replacement: "x",
            expectedTokenizedRange: UTF16Range(location: 10, length: 11)
        ),
        DocumentEdit(
            name: "opening a block comment",
            language: "swift",
            text: "let a = 1\nlet b = 2\nlet c = 3\n",
            location: 10,
            length: 0,
            replacement: "/* ",
            expectedTokenizedRange: UTF16Range(location: 10, length: 23)
        ),
        DocumentEdit(
            name: "closing a block comment",
            language: "swift",
            text: "/* a\nlet b = 2\nlet c = 3\n",
            location: 4,
            length: 0,
            replacement: " */",
            expectedTokenizedRange: UTF16Range(location: 0, length: 28)
        ),
        DocumentEdit(
            name: "joining two lines",
            language: "swift",
            text: "let a = 1\nlet b = 2\nlet c = 3",
            location: 9,
            length: 1,
            replacement: " ",
            expectedTokenizedRange: UTF16Range(location: 0, length: 20)
        ),
        DocumentEdit(
            name: "splitting a line",
            language: "swift",
            text: "let a = \"x\"\nlet b = 2",
            location: 8,
            length: 0,
            replacement: "\r\n",
            expectedTokenizedRange: UTF16Range(location: 0, length: 14)
        ),
        DocumentEdit(
            name: "replacing everything",
            language: "swift",
            text: "let a = 1\nlet b = 2",
            location: 0,
            length: 19,
            replacement: "",
            expectedTokenizedRange: UTF16Range(location: 0, length: 0)
        ),
        DocumentEdit(
            name: "appending at the end",
            language: "swift",
            text: "let a = 1\n",
            location: 10,
            length: 0,
            replacement: "func",
            expectedTokenizedRange: UTF16Range(location: 10, length: 4)
        ),
        DocumentEdit(
            name: "fencing code in Markdown",
            language: "markdown",
            text: "# Title\n\nlet a = 1\n\nText\n",
            location: 9,
            length: 0,
            replacement: "```swift\n",
            expectedTokenizedRange: nil
        ),
        DocumentEdit(
            name: "commenting after an enum case",
            language: "swift",
            text: "enum E {\ncase\nx\n}",
            location: 13,
            length: 0,
            replacement: " // comment",
            expectedTokenizedRange: nil
        ),
        DocumentEdit(
            name: "splitting a CRLF pair",
            language: "swift",
            text: "let a = 1\r\nlet b = 2",
            location: 10,
            length: 0,
            replacement: "x",
            expectedTokenizedRange: nil
        ),
        DocumentEdit(
            name: "joining a carriage return with a line feed",
            language: "swift",
            text: "let a = 1\rlet b = \"x\"",
            location: 10,
            length: 0,
            replacement: "\n",
            expectedTokenizedRange: nil
        ),
        DocumentEdit(
            name: "replacing a whole line",
            language: "swift",
            text: "let a = 1\nlet b = 2\nlet c = 3\n",
            location: 0,
            length: 10,
            replacement: "let d = 4\n",
            expectedTokenizedRange: UTF16Range(location: 0, length: 10)
        ),
        DocumentEdit(
            name: "commenting before a line separator",
            language: "javascript",
            text: "let a\u{2028}const x = 1",
            location: 0,
            length: 0,
            replacement: "// ",
            expectedTokenizedRange: nil
        ),
        DocumentEdit(
            name: "editing an emoji line",
            language: "swift",
            text: "let 🙂 = 1\nlet b = \"🙂\"\n",
            location: 16,
            length: 0,
            replacement: "é",
            expectedTokenizedRange: UTF16Range(location: 11, length: 14)
        ),
    ]

    /// Names the case in test results.
    let name: String

    /// Holds the language identifier.
    let language: String

    /// Holds the text before the edit.
    let text: String

    /// Holds the UTF-16 offset where the edit starts.
    let location: Int

    /// Holds the UTF-16 length of the replaced text.
    let length: Int

    /// Holds the inserted text.
    let replacement: String

    /// Holds the range the edit should tokenize again, or `nil` when the
    /// case does not check it.
    let expectedTokenizedRange: UTF16Range?

    /// Names the case in test results.
    var testDescription: String {
        name
    }
}
