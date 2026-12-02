import CZlib
import Foundation

/// Reads the grammar pack bundled with the package and compiles each
/// language's grammar on first use.
///
/// The pack holds every grammar as a separate zlib stream behind a JSON
/// index, so a language inflates and parses only the grammars it can reach.
/// Inflated grammars and compiled languages are cached for the life of the
/// pack and shared between threads.
final class TextMateGrammarPack: Sendable {
    /// Holds the pack bundled with the package, or the error that loading it
    /// produced.
    static let bundled = loadBundled()

    /// Locates the pack resource bundled with the package.
    static var bundledURL: URL? {
        Bundle.module.url(forResource: "Grammars", withExtension: "pack", subdirectory: "TextMate")
    }

    /// Opens the pack bundled with the package.
    ///
    /// - Returns: The pack, or the error that loading it produced.
    private static func loadBundled() -> Result<TextMateGrammarPack, TextMateError> {
        guard let url = bundledURL else {
            return .failure(.invalidPack("The bundled grammar pack is missing."))
        }
        do throws(TextMateError) {
            return .success(try TextMateGrammarPack(contentsOf: url))
        } catch {
            return .failure(error)
        }
    }

    /// Holds the pack's bytes, which stay mapped from the file when possible.
    private let data: Data

    /// Holds the offset of the first compressed grammar.
    private let payloadOffset: Int

    /// Holds each grammar's location in the pack by name.
    private let grammarsByName: [String: PackIndex.Grammar]

    /// Holds each language's grammar and closure by identifier.
    private let languages: [String: PackIndex.Language]

    /// Describes how callers find each of the pack's languages, in index
    /// order.
    let languageDescriptions: [PackedLanguage]

    /// Holds the grammars inflated and parsed so far, by name.
    private let rawGrammars = OnceCache<RawGrammar>()

    /// Holds the languages compiled so far, by identifier.
    private let compiledLanguages = OnceCache<TextMateGrammar>()

    /// Opens a pack file.
    ///
    /// - Parameter url: The pack's location.
    /// - Throws: ``TextMateError/invalidPack(_:)`` when the file cannot be
    ///   read or its index is malformed.
    convenience init(contentsOf url: URL) throws(TextMateError) {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw .invalidPack("The grammar pack could not be read. \(error)")
        }
        try self.init(data: data)
    }

    /// Reads a pack from memory.
    ///
    /// - Parameter data: The pack's bytes.
    /// - Throws: ``TextMateError/invalidPack(_:)`` when the index is
    ///   malformed.
    init(data: Data) throws(TextMateError) {
        let headerLength = Self.magic.count + 4
        guard data.count >= headerLength, data.prefix(Self.magic.count).elementsEqual(Self.magic)
        else {
            throw .invalidPack("The grammar pack has an unknown format.")
        }
        let indexLength = data.dropFirst(Self.magic.count).prefix(4).reversed().reduce(0) {
            $0 << 8 | Int($1)
        }
        guard data.count >= headerLength + indexLength else {
            throw .invalidPack("The grammar pack index is truncated.")
        }
        let index: PackIndex
        do {
            index = try JSONDecoder().decode(
                PackIndex.self,
                from: data.dropFirst(headerLength).prefix(indexLength)
            )
        } catch {
            throw .invalidPack("The grammar pack index is malformed. \(error)")
        }
        guard index.schemaVersion == 1 else {
            throw .invalidPack("The grammar pack uses index schema \(index.schemaVersion).")
        }

        let payloadOffset = headerLength + indexLength
        for grammar in index.grammars {
            guard grammar.offset >= 0, grammar.compressedLength > 0,
                grammar.offset <= data.count - payloadOffset,
                grammar.compressedLength <= data.count - payloadOffset - grammar.offset
            else {
                throw .invalidPack("The grammar \(grammar.name) lies outside the pack.")
            }
            guard grammar.length > 0,
                grammar.length / Self.maximumInflationRatio <= grammar.compressedLength
            else {
                throw .invalidPack("The grammar \(grammar.name) has an impossible length.")
            }
        }

        self.data = data
        self.payloadOffset = payloadOffset
        grammarsByName = Dictionary(index.grammars.map { ($0.name, $0) }) { _, last in last }
        languages = Dictionary(index.languages.map { ($0.id, $0) }) { _, last in last }
        languageDescriptions = index.languages.map { language in
            PackedLanguage(
                id: language.id,
                displayName: language.displayName,
                aliases: language.aliases,
                fileExtensions: language.fileExtensions,
                filenames: language.filenames
            )
        }
    }

    /// Lists the identifiers of the pack's languages.
    var languageIDs: [String] {
        languages.keys.sorted()
    }

    /// Returns the root scope of a language's grammar.
    ///
    /// - Parameter languageID: A language identifier from the pack.
    /// - Returns: The scope, or `nil` when the pack has no such language.
    func scopeName(forLanguage languageID: String) -> String? {
        languages[languageID].flatMap { grammarsByName[$0.grammar]?.scopeName }
    }

    /// Returns a language's compiled grammar, compiling it on first use.
    ///
    /// - Parameter languageID: A language identifier from the pack.
    /// - Returns: The grammar, or `nil` when the pack has no such language.
    /// - Throws: ``TextMateError`` when the language's grammar cannot be
    ///   inflated or compiled.
    func grammar(forLanguage languageID: String) throws(TextMateError) -> TextMateGrammar? {
        guard let language = languages[languageID],
            let root = grammarsByName[language.grammar]
        else {
            return nil
        }
        return try compiledLanguages.value(forKey: languageID) { () throws(TextMateError) in
            let provider = PackGrammarProvider(
                pack: self,
                grammars: language.closure.compactMap { grammarsByName[$0] }
            )
            return try TextMateGrammar(scopeName: root.scopeName, provider: provider)
        }
    }

    /// Returns a grammar by name, inflating and parsing it on first use.
    ///
    /// - Parameter name: The grammar's name in the pack.
    /// - Returns: The grammar, or `nil` when the pack has no such grammar.
    /// - Throws: ``TextMateError`` when the grammar's stream is corrupt or
    ///   its JSON is malformed.
    fileprivate func rawGrammar(named name: String) throws(TextMateError) -> RawGrammar? {
        guard let entry = grammarsByName[name] else {
            return nil
        }
        return try rawGrammars.value(forKey: name) { () throws(TextMateError) in
            guard let bytes = inflate(entry) else {
                throw .invalidPack("The grammar \(name) is corrupt.")
            }
            return try RawGrammar(json: bytes)
        }
    }

    /// Inflates one grammar's zlib stream.
    ///
    /// - Parameter entry: The grammar's index entry.
    /// - Returns: The grammar's JSON bytes, or `nil` when the stream is
    ///   corrupt.
    private func inflate(_ entry: PackIndex.Grammar) -> [UInt8]? {
        let start = data.startIndex + payloadOffset + entry.offset
        let compressed = data[start..<(start + entry.compressedLength)]
        var output = [UInt8](repeating: 0, count: entry.length)
        var outputLength = uLongf(entry.length)
        let status = compressed.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                uncompress(
                    destination.baseAddress?.assumingMemoryBound(to: Bytef.self),
                    &outputLength,
                    source.baseAddress?.assumingMemoryBound(to: Bytef.self),
                    uLong(source.count)
                )
            }
        }
        guard status == Z_OK, outputLength == entry.length else {
            return nil
        }
        return output
    }

    /// Identifies the pack format in the first bytes of the file.
    private static let magic = Array("RHTMGP01".utf8)

    /// Holds the most a zlib stream can expand.
    ///
    /// It bounds the buffer a grammar may ask for before its stream is
    /// checked. The zlib technical details give 1032:1 as deflate's limit
    /// (https://zlib.net/zlib_tech.html, 2026-12-02).
    private static let maximumInflationRatio = 1032
}

/// Builds each value once per key and shares it between threads.
///
/// Concurrent first requests for one key wait for a single build instead of
/// each building a copy. A failed build is not cached, so a later request
/// tries again.
private final class OnceCache<Value: Sendable>: Sendable {
    /// Guards one key's value while it is built.
    private final class Slot: Sendable {
        /// Holds the built value, or `nil` before the first successful build.
        let value = LockedValue<Value?>(nil)
    }

    /// Holds one slot per key requested so far.
    private let slots = LockedValue<[String: Slot]>([:])

    /// Returns the value for a key, building it on first use.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - build: Builds the value when none is cached.
    /// - Returns: The cached or newly built value.
    /// - Throws: ``TextMateError`` when `build` fails.
    func value(
        forKey key: String,
        build: () throws(TextMateError) -> Value
    ) throws(TextMateError) -> Value {
        let slot = slots.withLock { slots in
            if let slot = slots[key] {
                return slot
            }
            let slot = Slot()
            slots[key] = slot
            return slot
        }
        return try slot.value.withLock { (value: inout Value?) throws(TextMateError) -> Value in
            if let value {
                return value
            }
            let built = try build()
            value = built
            return built
        }
    }
}

/// Serves one language's grammars from the pack.
///
/// Only the grammars in the language's closure are visible, which matches
/// what Shiki loads for that language.
private struct PackGrammarProvider: GrammarProvider {
    /// Holds the pack the grammars come from.
    let pack: TextMateGrammarPack

    /// Holds the visible grammars' names by root scope.
    let namesByScope: [String: String]

    /// Holds the visible grammars that inject themselves into other scopes.
    let injectors: [PackIndex.Grammar]

    /// Creates a provider for a language's closure.
    ///
    /// - Parameters:
    ///   - pack: The pack the grammars come from.
    ///   - grammars: The grammars the language may load, in closure order.
    init(pack: TextMateGrammarPack, grammars: [PackIndex.Grammar]) {
        self.pack = pack
        namesByScope = Dictionary(grammars.map { ($0.scopeName, $0.name) }) { _, last in last }
        injectors = grammars.filter { !$0.injectTo.isEmpty }
    }

    /// Returns a visible grammar by root scope.
    ///
    /// - Parameter scopeName: A root scope such as `source.css`.
    /// - Returns: The grammar, or `nil` when it is not visible.
    /// - Throws: ``TextMateError`` when a visible grammar cannot be read.
    func grammar(forScope scopeName: String) throws(TextMateError) -> RawGrammar? {
        guard let name = namesByScope[scopeName] else {
            return nil
        }
        return try pack.rawGrammar(named: name)
    }

    /// Returns the visible grammars that inject themselves into a scope,
    /// shortest matching prefix first.
    ///
    /// - Parameter scopeName: The root scope of the document's grammar.
    /// - Returns: The injecting grammars' scope names.
    func injectionScopes(into scopeName: String) -> [String] {
        let parts = scopeName.split(separator: ".", omittingEmptySubsequences: false)
        var result: [String] = []
        for length in 1...max(parts.count, 1) {
            let prefix = parts.prefix(length).joined(separator: ".")
            for injector in injectors where injector.injectTo.contains(prefix) {
                result.append(injector.scopeName)
            }
        }
        return result
    }
}

/// Describes the JSON index at the start of the grammar pack.
private struct PackIndex: Decodable, Sendable {
    /// Locates one compressed grammar.
    struct Grammar: Decodable, Sendable {
        /// Names the grammar, such as `shellscript`.
        let name: String

        /// Holds the grammar's root scope.
        let scopeName: String

        /// Holds the stream's offset from the end of the index.
        let offset: Int

        /// Holds the stream's length.
        let compressedLength: Int

        /// Holds the grammar's length after inflating.
        let length: Int

        /// Lists the scopes the grammar injects itself into.
        let injectTo: [String]
    }

    /// Maps a language to its grammar and the grammars it may load.
    struct Language: Decodable, Sendable {
        /// Holds the language identifier.
        let id: String

        /// Holds the name shown to people.
        let displayName: String

        /// Lists other identifiers callers may use.
        let aliases: [String]

        /// Lists lowercase file extensions without a leading period.
        let fileExtensions: [String]

        /// Lists exact filenames that select the language.
        let filenames: [String]

        /// Names the language's root grammar.
        let grammar: String

        /// Names every grammar the language may load, sorted.
        let closure: [String]
    }

    /// Identifies the index format.
    let schemaVersion: Int

    /// Lists the packed grammars.
    let grammars: [Grammar]

    /// Lists the pack's languages.
    let languages: [Language]
}

/// Describes how callers find one of the pack's languages.
struct PackedLanguage: Sendable, Equatable {
    /// Holds the canonical language identifier.
    let id: String

    /// Holds the name shown to people.
    let displayName: String

    /// Lists other identifiers callers may use.
    let aliases: [String]

    /// Lists lowercase file extensions without a leading period.
    let fileExtensions: [String]

    /// Lists exact filenames that select the language.
    let filenames: [String]
}
