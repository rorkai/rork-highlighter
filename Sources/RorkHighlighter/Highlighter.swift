import Foundation

/// Creates one-shot highlights and incremental document sessions.
///
/// `Highlighter` is immutable and safe to share across tasks. Each one-shot
/// operation tokenizes its own document, while ``HighlightSession`` owns
/// mutable state inside an actor.
public struct Highlighter: Sendable {
    /// Holds the immutable language definitions available to the highlighter.
    public let catalog: LanguageCatalog

    /// Creates a highlighter with the package's bundled language catalog.
    ///
    /// - Throws: ``HighlighterError`` when the bundled grammar pack cannot be
    ///   loaded.
    public init() throws(HighlighterError) {
        self.init(catalog: try .standard())
    }

    /// Creates a highlighter with an explicit language catalog.
    ///
    /// - Parameter catalog: The languages available to highlighting
    ///   operations.
    public init(catalog: LanguageCatalog) {
        self.catalog = catalog
    }

    /// Highlights an immutable source string in one operation.
    ///
    /// - Parameters:
    ///   - text: The complete source text.
    ///   - language: The canonical identifier or alias of the root language.
    /// - Returns: A snapshot containing the source and ordered highlight spans.
    /// - Throws: ``HighlighterError`` when the language is unavailable or its
    ///   grammar cannot be compiled.
    public func highlight(
        _ text: String,
        as language: LanguageID
    ) throws(HighlighterError) -> HighlightSnapshot {
        let definition = try languageDefinition(for: language)
        let document = try makeDocument(text, language: definition)
        return HighlightSnapshot(
            document: document,
            language: definition.id,
            revision: 0,
            highlights: document.highlights
        )
    }

    /// Highlights an immutable source string using its filename or extension.
    ///
    /// - Parameters:
    ///   - text: The complete source text.
    ///   - fileURL: The source file whose name identifies its language.
    /// - Returns: A snapshot containing the source and ordered highlight spans.
    /// - Throws: ``HighlighterError`` when the file type is unknown or the
    ///   language's grammar cannot be compiled.
    public func highlight(
        _ text: String,
        for fileURL: URL
    ) throws(HighlighterError) -> HighlightSnapshot {
        guard let language = catalog.language(for: fileURL) else {
            let unresolvedName =
                fileURL.pathExtension.isEmpty
                ? fileURL.lastPathComponent
                : fileURL.pathExtension
            throw HighlighterError.unknownLanguage(
                LanguageID(unresolvedName)
            )
        }
        return try highlight(text, as: language.id)
    }

    /// Opens an actor-isolated session for a changing source string.
    ///
    /// - Parameters:
    ///   - text: The initial source text.
    ///   - language: The canonical identifier or alias of the root language.
    /// - Returns: A session that tokenizes later edits incrementally.
    /// - Throws: ``HighlighterError`` when the language is unavailable or its
    ///   grammar cannot be compiled.
    public func makeSession(
        _ text: String,
        as language: LanguageID
    ) throws(HighlighterError) -> HighlightSession {
        let definition = try languageDefinition(for: language)
        return HighlightSession(
            language: definition.id,
            document: try makeDocument(text, language: definition)
        )
    }

    /// Resolves a requested identifier to its canonical definition.
    ///
    /// - Parameter identifier: The canonical identifier or alias to resolve.
    /// - Returns: The matching language definition.
    /// - Throws: ``HighlighterError/unknownLanguage(_:)`` when no definition
    ///   matches.
    private func languageDefinition(
        for identifier: LanguageID
    ) throws(HighlighterError) -> HighlightLanguage {
        guard let language = catalog.language(for: identifier) else {
            throw HighlighterError.unknownLanguage(identifier)
        }
        return language
    }

    /// Tokenizes a document with a language's grammar.
    ///
    /// - Parameters:
    ///   - text: The complete source text.
    ///   - language: The language of the text.
    /// - Returns: The tokenized document.
    /// - Throws: ``HighlighterError/invalidGrammar(language:message:)`` when
    ///   the grammar or a pattern the text reaches cannot be compiled.
    private func makeDocument(
        _ text: String,
        language: HighlightLanguage
    ) throws(HighlighterError) -> TextMateDocument {
        let grammar = try language.grammar()
        do throws(TextMateError) {
            return try TextMateDocument(text: text, grammar: grammar)
        } catch {
            throw HighlighterError.invalidGrammar(
                language: language.id,
                message: error.message
            )
        }
    }
}
