import Foundation

/// Describes failures produced while configuring or running a highlighter.
public enum HighlighterError: Error, Equatable, Sendable {
    /// A language or alias normalized to an empty identifier.
    case emptyLanguageIdentifier

    /// Two definitions attempted to register the same canonical identifier.
    case duplicateLanguage(LanguageID)

    /// Two definitions attempted to register the same alias.
    case duplicateAlias(LanguageID)

    /// Two definitions attempted to claim the same file extension.
    case duplicateFileExtension(String)

    /// Two definitions attempted to claim the same complete filename.
    case duplicateFilename(String)

    /// No registered definition matched the requested identifier.
    case unknownLanguage(LanguageID)

    /// A language's TextMate grammar could not be read or compiled.
    case invalidGrammar(language: LanguageID, message: String)

    /// A bundled resource could not be loaded.
    case missingResource(String)

    /// A bundled resource exists but cannot be read.
    case unreadableResource(resource: String, message: String)

    /// A UTF-16 range extends beyond the current text.
    case rangeOutOfBounds(range: UTF16Range, textLength: Int)

    /// A UTF-16 range does not align with Swift character boundaries.
    case invalidUTF16Boundary(UTF16Range)
}

/// Supplies localized descriptions without losing structured error cases.
extension HighlighterError: LocalizedError {
    /// Provides a stable, human-readable explanation for logs and user
    /// interfaces.
    public var errorDescription: String? {
        switch self {
        case .emptyLanguageIdentifier:
            "Language identifiers cannot be empty."
        case .duplicateLanguage(let language):
            "The language catalog contains more than one '\(language)' definition."
        case .duplicateAlias(let alias):
            "The language alias '\(alias)' belongs to more than one definition."
        case .duplicateFileExtension(let fileExtension):
            "The file extension '\(fileExtension)' belongs to more than one definition."
        case .duplicateFilename(let filename):
            "The filename '\(filename)' belongs to more than one definition."
        case .unknownLanguage(let language):
            "The language catalog does not contain '\(language)'."
        case .invalidGrammar(let language, let message):
            "The grammar for '\(language)' is invalid. \(message)"
        case .missingResource(let resource):
            "The bundled resource '\(resource)' is unavailable."
        case .unreadableResource(let resource, let message):
            "The bundled resource '\(resource)' could not be read. \(message)"
        case .rangeOutOfBounds(let range, let textLength):
            "The UTF-16 range \(range) exceeds the document length of \(textLength)."
        case .invalidUTF16Boundary(let range):
            "The UTF-16 range \(range) does not align with Swift character boundaries."
        }
    }
}
