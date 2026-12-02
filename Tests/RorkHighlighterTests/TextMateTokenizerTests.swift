import Foundation
import Testing

@testable import RorkHighlighter

/// Compares the TextMate tokenizer with reference tokens that
/// vscode-textmate produced for the same grammars and samples.
///
/// `make textmate-references` regenerates the references.
@Suite
struct TextMateTokenizerTests {
    /// Locates the TextMate fixtures inside the test bundle.
    static let fixtureDirectory = Bundle.module.resourceURL!
        .appendingPathComponent("Fixtures")
        .appendingPathComponent("TextMate")

    /// Lists the reference cases named in the fixture manifest.
    static let cases: [ReferenceCase] = {
        let data = try! Data(contentsOf: fixtureDirectory.appendingPathComponent("manifest.json"))
        return try! JSONDecoder().decode(Manifest.self, from: data).cases
    }()

    /// Holds every fixture grammar, loaded in file name order.
    static let grammars: GrammarCollection = {
        let directory = fixtureDirectory.appendingPathComponent("Grammars")
        let names = try! FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".json") }
            .sorted()
        return GrammarCollection(
            names.map { name in
                let data = try! Data(contentsOf: directory.appendingPathComponent(name))
                return try! RawGrammar(json: data)
            }
        )
    }()

    /// Confirms that every token of a sample has the reference's offsets and
    /// scopes.
    ///
    /// - Parameter referenceCase: The sample, grammar, and reference to
    ///   compare.
    /// - Throws: An error when a fixture cannot be read or a pattern does not
    ///   compile.
    @Test(arguments: cases)
    func matchesReferenceTokens(_ referenceCase: ReferenceCase) throws {
        let reference = try JSONDecoder().decode(
            ReferenceTokens.self,
            from: Data(
                contentsOf: Self.fixtureDirectory
                    .appendingPathComponent("References")
                    .appendingPathComponent("\(referenceCase.name).json")
            )
        )
        let sample = try String(
            contentsOf: Self.fixtureDirectory.appendingPathComponent(referenceCase.sample),
            encoding: .utf8
        )
        let actual = try Self.tokenize(sample, scopeName: referenceCase.scopeName)
        #expect(actual.count == reference.lines.count)

        var identical = 0
        var total = 0
        for (index, (actualLine, expectedLine)) in zip(actual, reference.lines).enumerated() {
            total += max(actualLine.count, expectedLine.count)
            for (actualToken, expectedToken) in zip(actualLine, expectedLine)
            where actualToken == expectedToken {
                identical += 1
            }
            if actualLine != expectedLine {
                Issue.record(
                    """
                    Line \(index + 1) of \(referenceCase.sample) differs.
                    Expected \(expectedLine)
                    Actual   \(actualLine)
                    """
                )
            }
        }
        #expect(identical == total)
    }

    /// Confirms that one grammar tokenizes the same way from many tasks at
    /// once, which shares its rule table and scanner cache.
    @Test
    func tokenizesConcurrently() async throws {
        let referenceCase = try #require(Self.cases.first { $0.name == "swift" })
        let sample = try String(
            contentsOf: Self.fixtureDirectory.appendingPathComponent(referenceCase.sample),
            encoding: .utf8
        )
        let grammar = try TextMateGrammar(scopeName: "source.swift", provider: Self.grammars)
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

    /// Tokenizes a sample with a newly compiled grammar.
    ///
    /// - Parameters:
    ///   - text: The sample text.
    ///   - scopeName: The root scope of the grammar.
    /// - Returns: The tokens of each line.
    /// - Throws: ``TextMateError`` when the grammar does not compile.
    static func tokenize(_ text: String, scopeName: String) throws -> [[ReferenceToken]] {
        try tokenize(text, with: TextMateGrammar(scopeName: scopeName, provider: grammars))
    }

    /// Tokenizes a sample line by line the way the reference generator does.
    ///
    /// Lines split at line feeds and drop a trailing carriage return. Token
    /// ends are clipped to the line because the tokenizer appends a newline.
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
        return try text.split(separator: "\n", omittingEmptySubsequences: false).map { rawLine in
            var line = Array(rawLine.utf8)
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
