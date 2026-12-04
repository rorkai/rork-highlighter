import Foundation

/// Describes one language, its TextMate grammar, and the metadata needed to
/// discover it.
///
/// Bundled languages compile their grammar the first time a document needs
/// it, and every highlighter shares the compiled grammar.
public struct HighlightLanguage: Identifiable, Sendable {
    /// Holds the canonical identifier used by API calls and serialized state.
    public let id: LanguageID

    /// Holds the human-readable language name used by documentation and tools.
    public let displayName: String

    /// Holds alternate identifiers accepted from callers.
    public let aliases: Set<LanguageID>

    /// Holds lowercase file extensions without a leading period.
    public let fileExtensions: Set<String>

    /// Holds lowercase filenames preferred over file-extension lookup.
    public let filenames: Set<String>

    /// Holds where the language's grammar comes from.
    private let source: GrammarSource

    /// Creates a language from TextMate grammars in JSON.
    ///
    /// The first grammar is the language's own. The embedded grammars are
    /// the ones it includes by scope name, such as the CSS grammar that an
    /// HTML grammar includes for `style` elements. An embedded grammar that
    /// lists scopes under `injectTo` injects itself into them.
    ///
    /// - Parameters:
    ///   - id: The canonical language identifier.
    ///   - displayName: The human-readable language name.
    ///   - aliases: The alternate names accepted by the language catalog.
    ///   - fileExtensions: The file extensions associated with the language.
    ///   - filenames: The exact filenames associated with the language.
    ///   - grammar: The language's TextMate grammar as JSON.
    ///   - embeddedGrammars: The TextMate grammars the language's grammar
    ///     includes, as JSON.
    /// - Throws: ``HighlighterError`` when the identifier is empty, a
    ///   grammar is not a valid TextMate grammar, or two grammars share a
    ///   scope name.
    public init(
        id: LanguageID,
        displayName: String,
        aliases: Set<LanguageID> = [],
        fileExtensions: Set<String> = [],
        filenames: Set<String> = [],
        grammar: Data,
        embeddedGrammars: [Data] = []
    ) throws(HighlighterError) {
        guard !id.rawValue.isEmpty else {
            throw HighlighterError.emptyLanguageIdentifier
        }
        let compiled: TextMateGrammar
        do throws(TextMateError) {
            let root = try RawGrammar(json: grammar)
            var grammars = [root]
            var scopeNames: Set<String> = [root.scopeName]
            for embedded in embeddedGrammars {
                let raw = try RawGrammar(json: embedded)
                guard scopeNames.insert(raw.scopeName).inserted else {
                    throw TextMateError.invalidGrammar(
                        "Two grammars share the scope \(raw.scopeName)."
                    )
                }
                grammars.append(raw)
            }
            compiled = try TextMateGrammar(
                scopeName: root.scopeName,
                provider: GrammarCollection(grammars)
            )
        } catch {
            throw HighlighterError.invalidGrammar(
                language: id,
                message: error.message
            )
        }
        self.init(
            id: id,
            displayName: displayName,
            aliases: aliases,
            fileExtensions: fileExtensions,
            filenames: filenames,
            source: .compiled(compiled)
        )
    }

    /// Creates a language whose grammar the bundled pack holds.
    ///
    /// - Parameters:
    ///   - description: The language's identifier and discovery metadata.
    ///   - pack: The pack that compiles the language's grammar.
    init(_ description: PackedLanguage, in pack: TextMateGrammarPack) {
        self.init(
            id: LanguageID(description.id),
            displayName: description.displayName,
            aliases: Set(description.aliases.map { LanguageID($0) }),
            fileExtensions: Set(description.fileExtensions),
            filenames: Set(description.filenames),
            source: .packed(pack, description.id)
        )
    }

    /// Creates a language after normalizing its discovery metadata.
    ///
    /// - Parameters:
    ///   - id: The canonical language identifier.
    ///   - displayName: The human-readable language name.
    ///   - aliases: The alternate names accepted by the language catalog.
    ///   - fileExtensions: The file extensions associated with the language.
    ///   - filenames: The exact filenames associated with the language.
    ///   - source: Where the language's grammar comes from.
    private init(
        id: LanguageID,
        displayName: String,
        aliases: Set<LanguageID>,
        fileExtensions: Set<String>,
        filenames: Set<String>,
        source: GrammarSource
    ) {
        self.id = id
        self.displayName = displayName
        self.aliases = aliases
        self.fileExtensions = Set(
            fileExtensions
                .map { LanguageNameNormalizer.fileExtension(from: $0) }
                .filter { !$0.isEmpty }
        )
        self.filenames = Set(
            filenames
                .map { LanguageNameNormalizer.filename(from: $0) }
                .filter { !$0.isEmpty }
        )
        self.source = source
    }

    /// Returns the language's compiled grammar.
    ///
    /// - Returns: The grammar, which bundled languages compile on first use.
    /// - Throws: ``HighlighterError/invalidGrammar(language:message:)`` when
    ///   the grammar cannot be read or compiled.
    func grammar() throws(HighlighterError) -> TextMateGrammar {
        switch source {
        case .compiled(let grammar):
            return grammar
        case .packed(let pack, let languageID):
            let grammar: TextMateGrammar?
            do throws(TextMateError) {
                grammar = try pack.grammar(forLanguage: languageID)
            } catch {
                throw HighlighterError.invalidGrammar(
                    language: id,
                    message: error.message
                )
            }
            guard let grammar else {
                throw HighlighterError.invalidGrammar(
                    language: id,
                    message: "The grammar pack has no grammar for this language."
                )
            }
            return grammar
        }
    }
}

/// Names where a language's grammar comes from.
private enum GrammarSource: Sendable {
    /// Holds a grammar compiled from caller-supplied JSON.
    case compiled(TextMateGrammar)

    /// Names a language of a grammar pack, which compiles it on first use.
    case packed(TextMateGrammarPack, String)
}
