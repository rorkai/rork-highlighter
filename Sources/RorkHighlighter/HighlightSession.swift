import Foundation

/// Owns the tokenized state of one changing document.
///
/// Actor isolation serializes edits. Callers may retain one session per open
/// document and submit edits from independent tasks without adding their own
/// lock.
public actor HighlightSession {
    /// Identifies the canonical root language selected at creation.
    public nonisolated let language: LanguageID

    /// Holds the text and the highlight spans of each line.
    private var document: TextMateDocument

    /// Holds the monotonically increasing document revision.
    private var revision: UInt64

    /// Caches the document's spans for the current revision.
    private var cachedHighlights: [HighlightSpan]?

    /// Creates a session around a tokenized document.
    ///
    /// - Parameters:
    ///   - language: The canonical root language.
    ///   - document: The tokenized initial text.
    init(language: LanguageID, document: TextMateDocument) {
        self.language = language
        self.document = document
        self.revision = 0
    }

    /// Returns the source text in the current revision.
    public var currentText: String {
        document.text
    }

    /// Returns the current document revision.
    public var currentRevision: UInt64 {
        revision
    }

    /// Returns the complete highlighting state of the current revision.
    ///
    /// - Returns: An immutable snapshot of the session state.
    /// - Throws: Never in this version. The error type stays so callers
    ///   written for earlier versions compile unchanged.
    public func snapshot() throws(HighlighterError) -> HighlightSnapshot {
        let highlights = cachedHighlights ?? document.highlights
        cachedHighlights = highlights
        return HighlightSnapshot(
            document: document,
            language: language,
            revision: revision,
            highlights: highlights
        )
    }

    /// Replaces a UTF-16 range and tokenizes the lines the edit can change.
    ///
    /// The returned snapshot is complete, while `invalidatedRanges` covers
    /// every line that was tokenized again, so a renderer can restyle only
    /// those lines. When tokenizing fails the session keeps its previous
    /// text and revision.
    ///
    /// - Parameters:
    ///   - range: The range in the current document revision.
    ///   - replacement: The source text that replaces `range`.
    /// - Returns: The new snapshot and its invalidation ranges.
    /// - Throws: ``HighlighterError`` when the range is invalid or a pattern
    ///   the new text reaches cannot be compiled.
    @discardableResult
    public func replaceCharacters(
        in range: UTF16Range,
        with replacement: String
    ) throws(HighlighterError) -> HighlightUpdate {
        guard range.upperBound <= document.utf16Length else {
            throw HighlighterError.rangeOutOfBounds(
                range: range,
                textLength: document.utf16Length
            )
        }
        guard let stringRange = Self.stringRange(for: range, in: document.text) else {
            throw HighlighterError.invalidUTF16Boundary(range)
        }

        let tokenizedRange: UTF16Range
        do throws(TextMateError) {
            tokenizedRange = try document.replace(
                stringRange,
                utf16Range: range,
                with: replacement
            )
        } catch {
            throw HighlighterError.invalidGrammar(language: language, message: error.message)
        }
        revision += 1
        cachedHighlights = nil

        return HighlightUpdate(
            replacedRange: range,
            replacementRange: UTF16Range(
                location: range.location,
                length: replacement.utf16.count
            ),
            invalidatedRanges: tokenizedRange.length > 0 ? [tokenizedRange] : [],
            snapshot: try snapshot()
        )
    }

    /// Converts a typed UTF-16 range without rounding split Unicode scalars.
    ///
    /// - Parameters:
    ///   - range: The UTF-16 range to convert.
    ///   - text: The source string that owns the indices.
    /// - Returns: A valid Swift range, or `nil` when either boundary lies
    ///   inside a Unicode scalar.
    private static func stringRange(
        for range: UTF16Range,
        in text: String
    ) -> Range<String.Index>? {
        let utf16 = text.utf16
        let lowerUTF16 = utf16.index(
            utf16.startIndex,
            offsetBy: range.location
        )
        let upperUTF16 = utf16.index(
            lowerUTF16,
            offsetBy: range.length
        )
        guard
            let lowerBound = String.Index(lowerUTF16, within: text.unicodeScalars),
            let upperBound = String.Index(upperUTF16, within: text.unicodeScalars)
        else {
            return nil
        }
        return lowerBound..<upperBound
    }
}
