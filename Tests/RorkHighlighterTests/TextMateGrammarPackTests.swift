import Foundation
import Testing

@testable import RorkHighlighter

/// Verifies the bundled grammar pack against reference tokens that
/// vscode-textmate produced for a sample of every language.
///
/// `make textmate-references` regenerates the references.
@Suite
struct TextMateGrammarPackTests {
    /// Lists the identifiers of the pack's languages, or nothing when the
    /// pack is unreadable, which ``coversEveryCatalogLanguage()`` reports.
    static let languageIDs = (try? TextMateGrammarPack.bundled.get().languageIDs) ?? []

    /// Confirms that the pack covers every language in the standard catalog.
    ///
    /// - Throws: An error when the catalog or the pack cannot be loaded.
    @Test
    func coversEveryCatalogLanguage() throws {
        let catalogIDs = try LanguageCatalog.standard().languages.map(\.id.rawValue).sorted()
        #expect(try TextMateGrammarPack.bundled.get().languageIDs == catalogIDs)
    }

    /// Confirms that every token of a language's sample has the reference's
    /// offsets and scopes.
    ///
    /// - Parameter languageID: The language to compare.
    /// - Throws: An error when a fixture cannot be read or the grammar does
    ///   not compile.
    @Test(arguments: languageIDs)
    func matchesReferenceTokens(_ languageID: String) throws {
        let directory = try TextMateFixtures.directory("TextMatePack")
        let reference = try JSONDecoder().decode(
            ReferenceTokens.self,
            from: Data(
                contentsOf:
                    directory
                    .appendingPathComponent("References")
                    .appendingPathComponent("\(languageID).json")
            )
        )
        let sample = try String(
            contentsOf:
                directory
                .appendingPathComponent("Samples")
                .appendingPathComponent("\(languageID).txt"),
            encoding: .utf8
        )
        let grammar = try #require(
            try TextMateGrammarPack.bundled.get().grammar(forLanguage: languageID)
        )
        TextMateFixtures.compare(
            try TextMateTokenizerTests.tokenize(sample, with: grammar),
            with: reference,
            sampleName: "the \(languageID) sample"
        )
    }

    /// Confirms that a language compiles once and that concurrent first
    /// requests share one compiled grammar.
    ///
    /// - Throws: ``TextMateError`` when a pack cannot be read or a grammar
    ///   does not compile.
    @Test
    func compilesEachLanguageOnce() async throws {
        let url = try #require(TextMateGrammarPack.bundledURL)
        let pack = try TextMateGrammarPack(contentsOf: url)
        let grammars = try await withThrowingTaskGroup(of: TextMateGrammar?.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    try pack.grammar(forLanguage: "markdown")
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        let first = try #require(try pack.grammar(forLanguage: "markdown"))
        #expect(grammars.allSatisfy { $0 === first })
        #expect(try pack.grammar(forLanguage: "not-a-language") == nil)
    }

    /// Confirms that a malformed pack reports an error instead of crashing.
    @Test
    func rejectsMalformedPack() {
        #expect(throws: TextMateError.self) {
            try TextMateGrammarPack(data: Data("RHTMGP01\u{FF}\u{FF}\u{FF}\u{7F}".utf8))
        }
        #expect(throws: TextMateError.self) {
            try TextMateGrammarPack(data: Data("not a pack".utf8))
        }
    }

    /// Lists index entries, as an offset and an inflated length, that no
    /// valid pack contains.
    static let impossibleEntries = [
        (offset: Int.max, length: 1),
        (offset: 0, length: -1),
        (offset: 0, length: Int.max),
    ]

    /// Confirms that index entries pointing past the pack, or asking for a
    /// length no stream could produce, are rejected when the pack opens.
    ///
    /// - Parameters:
    ///   - offset: The entry's offset.
    ///   - length: The entry's inflated length.
    @Test(arguments: impossibleEntries)
    func rejectsImpossibleEntries(offset: Int, length: Int) {
        let index = """
            {"schemaVersion":1,"languages":[],"grammars":[{"name":"a",\
            "scopeName":"source.a","offset":\(offset),"compressedLength":1,\
            "length":\(length),"injectTo":[]}]}
            """
        #expect(throws: TextMateError.self) {
            try TextMateGrammarPack(data: Self.pack(index: Data(index.utf8), payload: Data([0])))
        }
    }

    /// Confirms that a language fails to compile, rather than compiling
    /// without a grammar it includes, when that grammar's stream is corrupt.
    ///
    /// - Throws: An error when the bundled pack cannot be read.
    @Test
    func reportsCorruptIncludedGrammar() throws {
        let url = try #require(TextMateGrammarPack.bundledURL)
        var data = try Data(contentsOf: url)
        let headerLength = 12
        let indexLength = data[8..<12].reversed().reduce(0) { $0 << 8 | Int($1) }
        let index = try #require(
            try JSONSerialization.jsonObject(
                with: data[headerLength..<(headerLength + indexLength)])
                as? [String: Any]
        )
        let grammars = try #require(index["grammars"] as? [[String: Any]])
        let css = try #require(grammars.first { $0["name"] as? String == "css" })
        let offset = try #require(css["offset"] as? Int)
        let corrupted = headerLength + indexLength + offset + 8
        data[corrupted] ^= 0xFF

        let pack = try TextMateGrammarPack(data: data)
        #expect(throws: TextMateError.self) {
            try pack.grammar(forLanguage: "html")
        }
        #expect(try pack.grammar(forLanguage: "json") != nil)
    }

    /// Assembles a pack from an index and a payload.
    ///
    /// - Parameters:
    ///   - index: The index's JSON.
    ///   - payload: The bytes after the index.
    /// - Returns: The pack's bytes.
    private static func pack(index: Data, payload: Data) -> Data {
        var data = Data("RHTMGP01".utf8)
        withUnsafeBytes(of: UInt32(index.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(index)
        data.append(payload)
        return data
    }
}
