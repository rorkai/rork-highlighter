import Foundation
import Testing

@testable import RorkHighlighter

/// Verifies one-shot highlighting through the public API.
@Suite
struct HighlighterTests {
    /// Confirms bundled JSON produces the highlight names themes expect.
    @Test
    func highlightsJSON() throws {
        let highlighter = try Highlighter()
        let source = #"{"name":"Rork","count":2,"enabled":true}"#

        let snapshot = try highlighter.highlight(source, as: .json)
        let scopes = Set(snapshot.highlights.map(\.scope))

        #expect(snapshot.text == source)
        #expect(snapshot.language == .json)
        #expect(snapshot.revision == 0)
        #expect(scopes.contains("string.special.key"))
        #expect(scopes.contains("string"))
        #expect(scopes.contains("number"))
        #expect(scopes.contains("constant.builtin"))
        #expect(snapshot.highlights == snapshot.highlights.sorted())
    }

    /// Confirms Swift regular-expression literals retain nested regex scopes.
    @Test
    func highlightsRegexInjectedIntoSwift() throws {
        let highlighter = try Highlighter()
        let source = #"let matcher = /a+/"#
        let operatorRange = (source as NSString).range(of: "+")

        let snapshot = try highlighter.highlight(source, as: .swift)

        #expect(
            snapshot.highlights.contains {
                $0.scope == "operator"
                    && $0.range
                        == UTF16Range(
                            location: operatorRange.location,
                            length: operatorRange.length
                        )
            }
        )
    }

    /// Confirms a caller-supplied grammar highlights its own scopes and the
    /// scopes of an embedded grammar it includes by name.
    @Test
    func highlightsCustomGrammar() throws {
        let language = try HighlightLanguage(
            id: LanguageID("demo"),
            displayName: "Demo",
            fileExtensions: ["demo"],
            grammar: Data(Self.demoGrammar.utf8),
            embeddedGrammars: [Data(Self.innerGrammar.utf8)]
        )
        let highlighter = Highlighter(
            catalog: try LanguageCatalog(languages: [language])
        )

        let snapshot = try highlighter.highlight("demo <<42>>", as: LanguageID("demo"))

        #expect(
            snapshot.highlights == [
                HighlightSpan(scope: "keyword", range: UTF16Range(location: 0, length: 4)),
                HighlightSpan(scope: "number", range: UTF16Range(location: 7, length: 2)),
            ]
        )
    }

    /// Confirms an embedded grammar that names the root under `injectTo`
    /// adds its patterns to the root grammar.
    @Test
    func appliesInjectedGrammar() throws {
        let language = try HighlightLanguage(
            id: LanguageID("demo"),
            displayName: "Demo",
            grammar: Data(Self.demoGrammar.utf8),
            embeddedGrammars: [Data(Self.todoGrammar.utf8)]
        )
        let highlighter = Highlighter(
            catalog: try LanguageCatalog(languages: [language])
        )

        let snapshot = try highlighter.highlight("demo TODO", as: LanguageID("demo"))

        #expect(
            snapshot.highlights.contains(
                HighlightSpan(scope: "comment", range: UTF16Range(location: 5, length: 4))
            )
        )
    }

    /// Confirms a grammar that is not a TextMate grammar is rejected with
    /// the language it belongs to.
    @Test(arguments: [#"{"patterns":[]}"#, "[]", "{", "{\"scopeName\":\"source.a\nb\"}"])
    func rejectsInvalidGrammar(_ json: String) {
        do {
            _ = try HighlightLanguage(
                id: LanguageID("demo"),
                displayName: "Demo",
                grammar: Data(json.utf8)
            )
            Issue.record("\(json) is not a grammar.")
        } catch {
            guard case .invalidGrammar(let language, _) = error else {
                Issue.record("Unexpected error \(error).")
                return
            }
            #expect(language == LanguageID("demo"))
        }
    }

    /// Confirms an embedded grammar cannot take the scope of the language's
    /// own grammar.
    @Test
    func rejectsDuplicateScopes() {
        #expect(throws: HighlighterError.self) {
            try HighlightLanguage(
                id: LanguageID("demo"),
                displayName: "Demo",
                grammar: Data(Self.demoGrammar.utf8),
                embeddedGrammars: [Data(Self.demoGrammar.utf8)]
            )
        }
    }

    /// Confirms a capture with a group number past any pattern's groups is
    /// ignored, and a capture that includes its own rule is tokenized again
    /// only once, so neither crashes.
    ///
    /// - Throws: An error when the grammar does not compile.
    @Test
    func survivesHostileCaptures() throws {
        let grammar = #"""
            {
              "scopeName": "source.hostile",
              "patterns": [
                {
                  "match": "(y)",
                  "captures": { "9223372036854775807": { "name": "keyword.never" } },
                  "name": "string.y"
                },
                {
                  "match": "(x)",
                  "captures": {
                    "1": { "name": "keyword.x", "patterns": [{ "include": "$self" }] }
                  }
                }
              ]
            }
            """#
        let language = try HighlightLanguage(
            id: LanguageID("hostile"),
            displayName: "Hostile",
            grammar: Data(grammar.utf8)
        )
        let highlighter = Highlighter(catalog: try LanguageCatalog(languages: [language]))

        let snapshot = try highlighter.highlight("x y", as: LanguageID("hostile"))

        #expect(
            snapshot.highlights == [
                HighlightSpan(scope: "keyword", range: UTF16Range(location: 0, length: 1)),
                HighlightSpan(scope: "string", range: UTF16Range(location: 2, length: 1)),
            ]
        )
    }

    /// Confirms public ranges use Foundation-compatible UTF-16 offsets.
    @Test
    func reportsUnicodeRangesInUTF16() throws {
        let highlighter = try Highlighter()
        let source = #"{"emoji":"😀"}"#
        let expectedRange = (source as NSString).range(of: #""😀""#)

        let snapshot = try highlighter.highlight(source, as: .json)
        let emojiString = snapshot.highlights.first {
            $0.scope == "string"
                && $0.range
                    == UTF16Range(
                        location: expectedRange.location,
                        length: expectedRange.length
                    )
        }

        #expect(emojiString != nil)
    }

    /// Confirms file-based discovery selects the matching bundled language.
    @Test
    func highlightsUsingFileURL() throws {
        let highlighter = try Highlighter()
        let fileURL = URL(fileURLWithPath: "/tmp/settings.JSON")

        let snapshot = try highlighter.highlight(
            #"{"enabled":true}"#,
            for: fileURL
        )

        #expect(snapshot.language == .json)
    }

    /// Confirms typed UTF-16 ranges mirror standard range overlap semantics.
    @Test
    func comparesUTF16RangeOverlap() {
        let range = UTF16Range(location: 2, length: 4)

        #expect(range.overlaps(UTF16Range(location: 5, length: 2)))
        #expect(!range.overlaps(UTF16Range(location: 6, length: 2)))
        #expect(!range.overlaps(UTF16Range(location: 4, length: 0)))
    }

    /// Confirms spans with equal ranges sort by scope specificity and then
    /// lexical scope order.
    @Test
    func ordersEqualRangeHighlightSpansDeterministically() {
        let range = UTF16Range(location: 2, length: 4)
        let spans = [
            HighlightSpan(
                scopeComponents: ["variable", "property"],
                range: range
            ),
            HighlightSpan(scope: "variable", range: range),
            HighlightSpan(
                scopeComponents: ["variable", "parameter"],
                range: range
            ),
        ]

        #expect(
            spans.sorted().map(\.scope)
                == [
                    "variable",
                    "variable.parameter",
                    "variable.property",
                ]
        )
    }

    /// Confirms internal range provenance does not change public snapshot
    /// equality or hashing.
    @Test
    func ignoresRangeProvenanceInSnapshotValueSemantics() throws {
        let highlighter = try Highlighter()
        let parsed = try highlighter.highlight(
            "let value = 1",
            as: .swift
        )
        let reconstructed = HighlightSnapshot(
            text: parsed.text,
            language: parsed.language,
            revision: parsed.revision,
            highlights: parsed.highlights
        )

        #expect(parsed == reconstructed)
        #expect(Set([parsed, reconstructed]).count == 1)
    }

    /// Confirms Codable round trips preserve validated public value types.
    @Test
    func roundTripsValidatedCodableValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let range = UTF16Range(location: 12, length: 4)
        let decodedRange = try decoder.decode(
            UTF16Range.self,
            from: encoder.encode(range)
        )

        #expect(decodedRange == range)
    }

    /// Confirms decoding cannot create ranges that violate initializer
    /// invariants.
    @Test
    func rejectsInvalidDecodedUTF16Ranges() {
        let payloads = [
            #"{"location":-1,"length":1}"#,
            #"{"location":1,"length":-1}"#,
            #"{"location":\#(Int.max),"length":1}"#,
        ]

        for payload in payloads {
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(
                    UTF16Range.self,
                    from: Data(payload.utf8)
                )
            }
        }
    }

    /// Holds a grammar with one keyword and a block that embeds another
    /// grammar.
    private static let demoGrammar = #"""
        {
          "scopeName": "source.demo",
          "patterns": [
            { "match": "\\bdemo\\b", "name": "keyword.control.demo" },
            {
              "begin": "<<",
              "end": ">>",
              "name": "meta.embedded.block.inner",
              "patterns": [{ "include": "source.inner" }]
            }
          ]
        }
        """#

    /// Holds the grammar that the demo grammar embeds.
    private static let innerGrammar = #"""
        {
          "scopeName": "source.inner",
          "patterns": [{ "match": "\\d+", "name": "constant.numeric.inner" }]
        }
        """#

    /// Holds a grammar that injects itself into the demo grammar.
    private static let todoGrammar = #"""
        {
          "scopeName": "source.todo",
          "injectTo": ["source.demo"],
          "injectionSelector": "L:source.demo",
          "patterns": [{ "match": "TODO", "name": "comment.line.todo" }]
        }
        """#
}
