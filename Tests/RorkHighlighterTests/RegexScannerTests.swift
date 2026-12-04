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
    /// even after the scanner cached an earlier result for a long line.
    @Test
    func anchorsSearchPositionEveryTime() throws {
        let scanner = try RegexScanner(patterns: [#"\Ga"#])
        for subject in [ScannerSubject("aba"), Self.padded("aba")] {
            #expect(scanner.findNextMatch(in: subject, from: 0)?.captures.first?.start == 0)
            #expect(scanner.findNextMatch(in: subject, from: 1) == nil)
            #expect(scanner.findNextMatch(in: subject, from: 2)?.captures.first?.start == 2)
        }
    }

    /// Confirms that a compile error quotes the part of the pattern that
    /// Oniguruma names, which it reads from the pattern's own bytes.
    @Test
    func quotesPatternInCompileErrors() {
        #expect {
            try RegexScanner(patterns: [#"\k<missing>"#])
        } throws: { error in
            (error as? RegexCompilationError)?.message.contains("missing") == true
        }
    }

    /// Confirms that a search starting past the end of a line finds nothing
    /// on both search paths.
    @Test
    func findsNothingPastTheEnd() throws {
        let scanner = try RegexScanner(patterns: ["a", "$"])
        for subject in [ScannerSubject("aba"), Self.padded("aba")] {
            #expect(scanner.findNextMatch(in: subject, from: subject.bytes.count + 1) == nil)
            #expect(scanner.findNextMatch(in: subject, from: 1_000_000) == nil)
        }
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

    /// Confirms that cached results on long lines match a fresh search at
    /// every position and on lines that alternate between calls.
    @Test
    func reusedResultsMatchFreshSearches() throws {
        let patterns = [#"\b[a-z]+\b"#, #"\d+"#, #"\s+"#, "[(){}]"]
        let shared = try RegexScanner(patterns: patterns)
        let lines = [
            Self.padded("let value = (count + 42) { x }"),
            Self.padded("value = 7"),
        ]

        for line in lines + lines {
            for position in 0...40 {
                let fresh = try RegexScanner(patterns: patterns)
                #expect(
                    shared.findNextMatch(in: line, from: position)
                        == fresh.findNextMatch(in: line, from: position)
                )
            }
        }
    }

    /// Confirms that the set search of short lines and the cached search of
    /// long lines find the same matches.
    @Test
    func searchesShortAndLongLinesAlike() throws {
        let scanner = try RegexScanner(
            patterns: [#"\b[a-z]+\b"#, #"\d+"#, #"\s+"#, "[(){}]", #"(?<=\()c(o)"#]
        )
        let line = "let value = (count + 42) { x }"
        let short = ScannerSubject(line)
        let long = Self.padded(line)
        #expect(short.bytes.count < RegexScanner.setSearchLimit)
        #expect(long.bytes.count >= RegexScanner.setSearchLimit)

        for position in 0...short.bytes.count {
            #expect(
                scanner.findNextMatch(in: short, from: position)
                    == scanner.findNextMatch(in: long, from: position)
            )
        }
    }

    /// Returns a line that no test pattern matches past its text and that is
    /// long enough for the scanner's cached search.
    ///
    /// - Parameter text: The text at the start of the line.
    /// - Returns: The padded line.
    private static func padded(_ text: String) -> ScannerSubject {
        ScannerSubject(text + String(repeating: "~", count: RegexScanner.setSearchLimit))
    }

    /// Confirms that searching another long line between two searches of
    /// one line does not change the second answer.
    ///
    /// The `\K` pattern's cached match starts after text the pattern
    /// consumed, so a fresh search from that position finds nothing. The
    /// answer must therefore come from the line's own cache, whatever other
    /// lines the scanner searched in between.
    @Test
    func keepsEachLinesResultsApart() throws {
        let patterns = ["a", #"a\Kb"#]
        let serialScanner = try RegexScanner(patterns: patterns)
        let serialLine = Self.padded(" ab")
        _ = serialScanner.findNextMatch(in: serialLine, from: 0)
        let serial = serialScanner.findNextMatch(in: serialLine, from: 2)

        let scanner = try RegexScanner(patterns: patterns)
        let line = Self.padded(" ab")
        _ = scanner.findNextMatch(in: line, from: 0)
        _ = scanner.findNextMatch(in: Self.padded("zz"), from: 0)
        let interleaved = scanner.findNextMatch(in: line, from: 2)

        #expect(serial?.patternIndex == 1)
        #expect(interleaved == serial)
    }

    /// Confirms that concurrent searches through one scanner return the same
    /// results as serial ones, on short lines and on long lines that use the
    /// result cache.
    @Test
    func searchesConcurrently() async throws {
        let scanner = try RegexScanner(patterns: [#"[A-Z]\w*"#, #"\d+"#])
        let subjects = (0..<16).map { index in
            let text = "value \(index) Name\(index) more \(index * 7)"
            return index.isMultiple(of: 4) ? Self.padded(text) : ScannerSubject(text)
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
