/// Captures the complete highlighting state of one document revision.
public struct HighlightSnapshot: Hashable, Sendable {
    /// Holds the source text represented by the snapshot.
    public let text: String

    /// Identifies the root language used to parse the text.
    public let language: LanguageID

    /// Identifies the document revision represented by the snapshot.
    public let revision: UInt64

    /// Holds every highlight span in deterministic application order.
    public let highlights: [HighlightSpan]

    /// Holds the UTF-16 length of the leading source whose highlights are
    /// settled.
    ///
    /// Each line's highlights depend only on its own text and the lines
    /// before it, so appending source can change only the last line, and the
    /// line before it when that one ends in a lone carriage return. The
    /// boundary is the start of those lines, and highlights before it stay the
    /// same however a streamed document continues. Highlighter-produced
    /// snapshots always carry a value. The value is `nil` when a snapshot was
    /// assembled by hand, and it stays out of snapshot equality like other
    /// derived metadata.
    public let stableUTF16Length: Int?

    /// Caches the Foundation-native length used by incremental renderers.
    let utf16Length: Int

    /// Records whether every range came from the tokenizer.
    ///
    /// Publicly constructed snapshots remain untrusted because their spans
    /// can contain arbitrary offsets. Tokenized snapshots use this marker to
    /// avoid repeating a complete Unicode boundary scan and keep the
    /// tokenizer's source ordering while rendering.
    let hasTrustedHighlightRanges: Bool

    /// Creates an immutable highlighting snapshot.
    ///
    /// - Parameters:
    ///   - text: The source text represented by the snapshot.
    ///   - language: The root language used to highlight the text.
    ///   - revision: The document revision represented by the snapshot.
    ///   - highlights: The highlight spans in deterministic application order.
    ///   - stableUTF16Length: The length of the leading source whose highlights are
    ///     settled, or `nil` when that boundary is unknown.
    public init(
        text: String,
        language: LanguageID,
        revision: UInt64,
        highlights: [HighlightSpan],
        stableUTF16Length: Int? = nil
    ) {
        let utf16Length = text.utf16.count
        self.init(
            text: text,
            language: language,
            revision: revision,
            highlights: highlights,
            stableUTF16Length: stableUTF16Length.map {
                Self.scalarAlignedBoundary(
                    $0,
                    in: text,
                    utf16Length: utf16Length
                )
            },
            utf16Length: utf16Length,
            hasTrustedHighlightRanges: false
        )
    }

    /// Clamps a caller-supplied boundary to the text and its scalars.
    ///
    /// Highlighter-produced boundaries always land between lines, but hand-built
    /// snapshots can carry any number, and a boundary inside a surrogate
    /// pair would let clients build invalid UTF-16 ranges. The boundary
    /// rounds down to the nearest Unicode scalar boundary.
    ///
    /// - Parameters:
    ///   - value: The caller-supplied boundary.
    ///   - text: The snapshot source text.
    ///   - utf16Length: The UTF-16 length of the source text.
    /// - Returns: A boundary inside the text on a scalar boundary.
    private static func scalarAlignedBoundary(
        _ value: Int,
        in text: String,
        utf16Length: Int
    ) -> Int {
        let clamped = min(max(value, 0), utf16Length)
        guard clamped > 0, clamped < utf16Length else {
            return clamped
        }

        let utf16 = text.utf16
        let candidate = utf16.index(
            utf16.startIndex,
            offsetBy: clamped
        )
        guard String.Index(candidate, within: text.unicodeScalars) == nil else {
            return clamped
        }
        return clamped - 1
    }

    /// Creates a snapshot of a tokenized document whose ranges are already
    /// trusted.
    ///
    /// The tokenizer emits UTF-16 boundaries from the same text the snapshot
    /// carries, so native rendering can consume those ranges without
    /// validating every boundary again.
    ///
    /// - Parameters:
    ///   - document: The tokenized document.
    ///   - language: The root language used to tokenize the text.
    ///   - revision: The document revision represented by the snapshot.
    ///   - highlights: The document's ordered highlight spans.
    init(
        document: TextMateDocument,
        language: LanguageID,
        revision: UInt64,
        highlights: [HighlightSpan]
    ) {
        self.init(
            text: document.text,
            language: language,
            revision: revision,
            highlights: highlights,
            stableUTF16Length: document.stableUTF16Length,
            utf16Length: document.utf16Length,
            hasTrustedHighlightRanges: true
        )
    }

    /// Creates a snapshot with explicit range provenance.
    ///
    /// - Parameters:
    ///   - text: The source text represented by the snapshot.
    ///   - language: The root language used to highlight the text.
    ///   - revision: The document revision represented by the snapshot.
    ///   - highlights: The ordered captures applied during rendering.
    ///   - stableUTF16Length: The settled prefix length, or `nil` when that
    ///     boundary is unknown.
    ///   - utf16Length: The UTF-16 length of the source text.
    ///   - hasTrustedHighlightRanges: Whether the tokenizer produced the
    ///     span ranges.
    private init(
        text: String,
        language: LanguageID,
        revision: UInt64,
        highlights: [HighlightSpan],
        stableUTF16Length: Int?,
        utf16Length: Int,
        hasTrustedHighlightRanges: Bool
    ) {
        self.text = text
        self.language = language
        self.revision = revision
        self.highlights = highlights
        self.stableUTF16Length = stableUTF16Length
        self.utf16Length = utf16Length
        self.hasTrustedHighlightRanges =
            hasTrustedHighlightRanges
    }

    /// Compares the observable highlighting state of two snapshots.
    ///
    /// Range provenance and the derived stability boundary affect rendering
    /// work but not the snapshot value that callers observe.
    ///
    /// - Parameters:
    ///   - lhs: The snapshot on the left side of the comparison.
    ///   - rhs: The snapshot on the right side of the comparison.
    /// - Returns: `true` when both snapshots describe the same highlighting.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text
            && lhs.language == rhs.language
            && lhs.revision == rhs.revision
            && lhs.highlights == rhs.highlights
    }

    /// Hashes the observable highlighting state of this snapshot.
    ///
    /// - Parameter hasher: The standard library hasher receiving each field.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(text)
        hasher.combine(language)
        hasher.combine(revision)
        hasher.combine(highlights)
    }
}
