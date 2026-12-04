import Foundation
import Testing

@testable import RorkHighlighter

/// Compares the TextMate tokenizer with reference tokens that
/// vscode-textmate produced for the same grammars and samples.
///
/// `make textmate-references` regenerates the references.
@Suite
struct TextMateTokenizerTests {
    /// Lists the reference cases named in the fixture manifest, or nothing
    /// when the manifest is unreadable, which ``listsReferenceCases()``
    /// reports.
    static let cases = (try? loadCases()) ?? []

    /// Holds every fixture grammar, loaded in file name order.
    static let grammars = Result { try loadGrammars() }

    /// Reads the reference cases from the fixture manifest.
    ///
    /// - Returns: The cases in manifest order.
    /// - Throws: An error when the manifest is missing or malformed.
    static func loadCases() throws -> [ReferenceCase] {
        let data = try Data(
            contentsOf: TextMateFixtures.directory("TextMate")
                .appendingPathComponent("manifest.json")
        )
        return try JSONDecoder().decode(Manifest.self, from: data).cases
    }

    /// Reads every fixture grammar in file name order.
    ///
    /// - Returns: The grammars.
    /// - Throws: An error when a grammar is missing or malformed.
    static func loadGrammars() throws -> GrammarCollection {
        let directory = try TextMateFixtures.directory("TextMate")
            .appendingPathComponent("Grammars")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".json") }
            .sorted()
        return GrammarCollection(
            try names.map { name in
                try RawGrammar(json: Data(contentsOf: directory.appendingPathComponent(name)))
            }
        )
    }

    /// Confirms that the manifest is readable and names cases, so the
    /// parameterized comparison cannot pass by running nothing.
    ///
    /// - Throws: An error when the manifest is missing or malformed.
    @Test
    func listsReferenceCases() throws {
        #expect(try !Self.loadCases().isEmpty)
    }

    /// Confirms that every token of a sample has the reference's offsets and
    /// scopes.
    ///
    /// - Parameter referenceCase: The sample, grammar, and reference to
    ///   compare.
    /// - Throws: An error when a fixture cannot be read or a pattern does not
    ///   compile.
    @Test(arguments: cases)
    func matchesReferenceTokens(_ referenceCase: ReferenceCase) throws {
        let directory = try TextMateFixtures.directory("TextMate")
        let reference = try JSONDecoder().decode(
            ReferenceTokens.self,
            from: Data(
                contentsOf:
                    directory
                    .appendingPathComponent("References")
                    .appendingPathComponent("\(referenceCase.name).json")
            )
        )
        let sample = try String(
            contentsOf: directory.appendingPathComponent(referenceCase.sample),
            encoding: .utf8
        )
        let grammar = try TextMateGrammar(
            scopeName: referenceCase.scopeName,
            provider: Self.grammars.get()
        )
        TextMateFixtures.compare(
            try Self.tokenize(sample, with: grammar),
            with: reference,
            sampleName: referenceCase.sample
        )
    }

    /// Confirms that one grammar tokenizes the same way from many tasks at
    /// once, which shares its rule table and scanner cache.
    @Test
    func tokenizesConcurrently() async throws {
        let referenceCase = try #require(Self.cases.first { $0.name == "swift" })
        let sample = try String(
            contentsOf: TextMateFixtures.directory("TextMate")
                .appendingPathComponent(referenceCase.sample),
            encoding: .utf8
        )
        let grammar = try TextMateGrammar(
            scopeName: "source.swift",
            provider: Self.grammars.get()
        )
        let expected = try Self.tokenize(sample, with: grammar)

        let results = try await withThrowingTaskGroup(of: [[ReferenceToken]].self) { group in
            for _ in 0..<8 {
                group.addTask {
                    try Self.tokenize(sample, with: grammar)
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(results.count == 8)
        #expect(results.allSatisfy { $0 == expected })
    }

    /// Confirms that regions nested far deeper than a task's stack allows
    /// carry over to the next line and release without recursion.
    @Test
    func continuesDeeplyNestedRegions() async throws {
        let json = #"""
            {
              "scopeName": "source.deep",
              "patterns": [{ "include": "#paren" }],
              "repository": {
                "paren": {
                  "begin": "\\(",
                  "end": "\\)",
                  "name": "meta.paren.deep",
                  "patterns": [{ "include": "#paren" }]
                }
              }
            }
            """#
        let grammar = try TextMateGrammar(
            scopeName: "source.deep",
            provider: GrammarCollection([RawGrammar(json: Array(json.utf8))])
        )
        let depth = 100_000
        let (tokenCount, stateDepth) = try await Task.detached {
            let opened = try grammar.tokenizeLine(
                utf8: Array(repeating: UInt8(ascii: "("), count: depth),
                after: nil
            )
            let next = try grammar.tokenizeLine(utf8: Array("x".utf8), after: opened.state)
            return (next.tokens.count, next.state.depth)
        }.value

        #expect(tokenCount == 1)
        #expect(stateDepth == depth + 1)
    }

    /// Tokenizes a sample line by line the way the reference generator does.
    ///
    /// Lines split at line feed bytes and drop a trailing carriage return.
    /// Splitting the string instead would keep a CRLF pair together, because
    /// Swift treats it as one character. Token ends are clipped to the line
    /// because the tokenizer appends a newline.
    ///
    /// - Parameters:
    ///   - text: The sample text.
    ///   - grammar: The compiled grammar.
    /// - Returns: The tokens of each line.
    /// - Throws: ``TextMateError`` when a pattern does not compile.
    static func tokenize(
        _ text: String,
        with grammar: TextMateGrammar
    ) throws -> [[ReferenceToken]] {
        var state: StateStack?
        let lines = Array(text.utf8).split(
            separator: UInt8(ascii: "\n"),
            omittingEmptySubsequences: false
        )
        return try lines.map { rawLine in
            var line = Array(rawLine)
            if line.last == UInt8(ascii: "\r") {
                line.removeLast()
            }
            let result = try grammar.tokenizeLine(utf8: line, after: state)
            state = result.state
            return result.tokens.map { token in
                ReferenceToken(
                    start: min(token.start, line.count),
                    end: min(token.end, line.count),
                    scopes: token.scopes.scopeNames
                )
            }
        }
    }
}

/// Locates the test fixtures and compares tokens with references.
enum TextMateFixtures {
    /// Returns a fixture directory inside the test bundle.
    ///
    /// - Parameter name: The directory's name under `Fixtures`.
    /// - Returns: The directory's location.
    /// - Throws: ``MissingFixture`` when the bundle lacks the directory.
    static func directory(_ name: String) throws -> URL {
        guard
            let url = Bundle.module.url(
                forResource: name,
                withExtension: nil,
                subdirectory: "Fixtures"
            )
        else {
            throw MissingFixture(name: name)
        }
        return url
    }

    /// Records every line whose tokens differ from the reference.
    ///
    /// - Parameters:
    ///   - actual: The tokens of each line from the engine.
    ///   - reference: The reference tokens.
    ///   - sampleName: The sample's name in failure messages.
    static func compare(
        _ actual: [[ReferenceToken]],
        with reference: ReferenceTokens,
        sampleName: String
    ) {
        #expect(actual.count == reference.lines.count)
        for (index, (actualLine, expectedLine)) in zip(actual, reference.lines).enumerated()
        where actualLine != expectedLine {
            Issue.record(
                """
                Line \(index + 1) of \(sampleName) differs.
                Expected \(expectedLine)
                Actual   \(actualLine)
                """
            )
        }
    }
}

/// Reports a fixture directory missing from the test bundle.
struct MissingFixture: Error {
    /// Names the missing directory.
    let name: String
}

/// Describes the fixture manifest.
struct Manifest: Decodable {
    /// Lists the reference cases.
    let cases: [ReferenceCase]
}

/// Pairs a sample with the grammar that tokenizes it.
struct ReferenceCase: Decodable, Sendable, CustomTestStringConvertible {
    /// Names the reference file.
    let name: String

    /// Holds the root scope of the grammar.
    let scopeName: String

    /// Holds the sample path relative to the fixture directory.
    let sample: String

    /// Names the case in test results.
    var testDescription: String {
        name
    }
}

/// Holds the reference tokens of one sample.
struct ReferenceTokens: Decodable {
    /// Holds the tokens of each line.
    let lines: [[ReferenceToken]]
}

/// Describes one token by its UTF-8 offsets and scopes.
struct ReferenceToken: Decodable, Equatable, Sendable, CustomStringConvertible {
    /// Holds the UTF-8 offset where the token starts.
    let start: Int

    /// Holds the UTF-8 offset where the token ends.
    let end: Int

    /// Holds the scopes from the root outward.
    let scopes: [String]

    /// Shows the token compactly in failure messages.
    var description: String {
        "\(start)..<\(end) \(scopes.joined(separator: " "))"
    }

    /// Creates a token.
    ///
    /// - Parameters:
    ///   - start: The UTF-8 offset where the token starts.
    ///   - end: The UTF-8 offset where the token ends.
    ///   - scopes: The scopes from the root outward.
    init(start: Int, end: Int, scopes: [String]) {
        self.start = start
        self.end = end
        self.scopes = scopes
    }

    /// Decodes a token stored as `[start, end, scopes]`.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: A decoding error when the array has another shape.
    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        start = try container.decode(Int.self)
        end = try container.decode(Int.self)
        scopes = try container.decode([String].self)
    }
}
