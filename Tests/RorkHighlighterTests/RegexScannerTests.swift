import Testing

@testable import RorkHighlighter

/// Verifies the Oniguruma scanner that TextMate grammars search with.
@Suite
struct RegexScannerTests {
    /// Confirms that the leftmost match wins and that the earlier pattern
    /// wins a tie.
    @Test
    func prefersLeftmostMatchThenEarlierPattern() throws {
        let scanner = try RegexScanner(patterns: ["b+", "a", "ab"])
        let subject = ScannerSubject("xxabb")

        let match = try #require(scanner.findNextMatch(in: subject, from: 0))
        #expect(match.patternIndex == 1)
        #expect(match.captures == [CaptureRange(start: 2, end: 3)])

        let later = try #require(scanner.findNextMatch(in: subject, from: 3))
        #expect(later.patternIndex == 0)
        #expect(later.captures == [CaptureRange(start: 3, end: 5)])
    }

    /// Confirms that groups which do not take part in a match report an
    /// empty range at -1.
    @Test
    func reportsMissingGroups() throws {
        let scanner = try RegexScanner(patterns: ["(a)|(b)"])
        let match = try #require(
            scanner.findNextMatch(in: ScannerSubject("b"), from: 0)
        )

        #expect(
            match.captures == [
                CaptureRange(start: 0, end: 1),
                CaptureRange(start: -1, end: -1),
                CaptureRange(start: 0, end: 1),
            ]
        )
        #expect(match.captures[1].length == 0)
    }

    /// Confirms that `\G` anchors at the search position on every call,
    /// even after the scanner cached an earlier result for the same line.
    @Test
    func anchorsSearchPositionEveryTime() throws {
        let scanner = try RegexScanner(patterns: [#"\Ga"#])
        let subject = ScannerSubject("aba")

        #expect(scanner.findNextMatch(in: subject, from: 0)?.captures.first?.start == 0)
        #expect(scanner.findNextMatch(in: subject, from: 1) == nil)
        #expect(scanner.findNextMatch(in: subject, from: 2)?.captures.first?.start == 2)
    }

    /// Confirms that lookbehind assertions see text before the search
    /// position.
    @Test
    func keepsTextBeforePositionVisible() throws {
        let scanner = try RegexScanner(patterns: ["(?<=let )name"])
        let match = try #require(
            scanner.findNextMatch(in: ScannerSubject("let name"), from: 4)
        )

        #expect(match.captures == [CaptureRange(start: 4, end: 8)])
    }

    /// Lists Oniguruma syntax that grammars rely on and that other engines
    /// lack or read differently, with the text each pattern should match.
    static let grammarSyntaxCases: [(String, String, CaptureRange)] = [
        (#"\h+"#, "zz1fG", CaptureRange(start: 2, end: 4)),
        ("a++b", "aaab", CaptureRange(start: 0, end: 4)),
        ("(?>ab|a)c", "abc", CaptureRange(start: 0, end: 3)),
        ("(?<=ab|xyz)c", "xyzc", CaptureRange(start: 3, end: 4)),
        (#"(?<p>\((?:[^()]|\g<p>)*\))"#, "f((a)(b))", CaptureRange(start: 1, end: 9)),
        (#"\p{Lu}\w*"#, "élan Élan", CaptureRange(start: 6, end: 11)),
    ]

    /// Confirms that each grammar syntax case compiles and matches.
    @Test(arguments: grammarSyntaxCases)
    func supportsGrammarSyntax(
        pattern: String,
        text: String,
        expected: CaptureRange
    ) throws {
        let scanner = try RegexScanner(patterns: [pattern])
        let match = try #require(
            scanner.findNextMatch(in: ScannerSubject(text), from: 0)
        )

        #expect(match.captures[0] == expected)
    }

    /// Confirms that offsets count UTF-8 code units.
    @Test
    func reportsUTF8Offsets() throws {
        let scanner = try RegexScanner(patterns: ["b"])
        let match = try #require(
            scanner.findNextMatch(in: ScannerSubject("ä😀b"), from: 0)
        )

        #expect(match.captures == [CaptureRange(start: 6, end: 7)])
    }

    /// Confirms that searching an empty line works and finds empty matches.
    @Test
    func searchesEmptySubject() throws {
        let scanner = try RegexScanner(patterns: ["x", "^$"])
        let match = try #require(
            scanner.findNextMatch(in: ScannerSubject(""), from: 0)
        )

        #expect(match.patternIndex == 1)
        #expect(match.captures == [CaptureRange(start: 0, end: 0)])
    }

    /// Confirms that an invalid pattern reports Oniguruma's message.
    @Test
    func rejectsInvalidPattern() {
        #expect {
            _ = try RegexScanner(patterns: ["ok", "(unclosed"])
        } throws: { error in
            guard let error = error as? RegexCompilationError else {
                return false
            }
            return error.pattern == "(unclosed" && error.message.contains("end pattern")
        }
    }

    /// Confirms that reused results match a fresh search at every position
    /// and on lines that alternate between scanners' calls.
    @Test
    func reusedResultsMatchFreshSearches() throws {
        let patterns = [#"\b[a-z]+\b"#, #"\d+"#, #"\s+"#, "[(){}]"]
        let shared = try RegexScanner(patterns: patterns)
        let lines = [
            ScannerSubject("let value = (count + 42) { x }"),
            ScannerSubject("value = 7"),
        ]

        for line in lines + lines {
            for position in 0...line.bytes.count {
                let fresh = try RegexScanner(patterns: patterns)
                #expect(
                    shared.findNextMatch(in: line, from: position)
                        == fresh.findNextMatch(in: line, from: position)
                )
            }
        }
    }

    /// Confirms that concurrent searches through one scanner return the same
    /// results as serial ones.
    @Test
    func searchesConcurrently() async throws {
        let scanner = try RegexScanner(patterns: [#"[A-Z]\w*"#, #"\d+"#])
        let subjects = (0..<16).map { index in
            ScannerSubject("value \(index) Name\(index) more \(index * 7)")
        }
        let expected = subjects.map { subject in
            (0...subject.bytes.count).map {
                scanner.findNextMatch(in: subject, from: $0)
            }
        }

        let results = await withTaskGroup(
            of: (Int, [ScannerMatch?]).self
        ) { group in
            for (index, subject) in subjects.enumerated() {
                group.addTask {
                    (
                        index,
                        (0...subject.bytes.count).map {
                            scanner.findNextMatch(in: subject, from: $0)
                        }
                    )
                }
            }
            var results = [[ScannerMatch?]](repeating: [], count: subjects.count)
            for await (index, matches) in group {
                results[index] = matches
            }
            return results
        }

        #expect(results == expected)
    }
}
