import Foundation
import Testing

@testable import RorkHighlighter

/// Verifies the stability boundary reported for streamed source prefixes.
@Suite("Stable length")
struct StableLengthTests {
    /// Verifies that a source without a line break settles nothing.
    ///
    /// Appending one character can change every token of the last line, as
    /// when an opening parenthesis turns a name into a call.
    @Test("Withholds a single line")
    func withholdsSingleLine() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight("let value = 42", as: .swift)

        #expect(snapshot.stableUTF16Length == 0)
    }

    /// Verifies that a trailing line break settles the complete source.
    @Test("Settles source ending in a line break")
    func settlesSourceEndingInLineBreak() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight("let value = 42\n", as: .swift)

        #expect(snapshot.stableUTF16Length == 15)
    }

    /// Verifies that the lines inside an open construct settle.
    ///
    /// The lines of an unterminated multiline string keep their highlights
    /// however the document continues, because a line's highlights depend
    /// only on the lines before it.
    @Test("Settles the finished lines of an open multiline string")
    func settlesFinishedLinesOfOpenString() throws {
        let highlighter = try Highlighter()
        let source = "let s = \"\"\"\nfirst line\nsecond"
        let snapshot = try highlighter.highlight(source, as: .swift)

        #expect(snapshot.stableUTF16Length == 23)
    }

    /// Verifies that a Windows line break counts as part of its line.
    @Test("Counts carriage returns in settled lines")
    func countsCarriageReturns() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight("let a = 1\r\nlet b", as: .swift)

        #expect(snapshot.stableUTF16Length == 11)
    }

    /// Verifies that the boundary counts UTF-16 units of non-ASCII lines.
    @Test("Measures settled lines in UTF-16")
    func measuresSettledLinesInUTF16() throws {
        let highlighter = try Highlighter()
        let firstLine = "let emoji = \"🚀🚀\"\n"
        let snapshot = try highlighter.highlight(firstLine + "let", as: .swift)

        #expect(snapshot.stableUTF16Length == firstLine.utf16.count)
    }

    /// Verifies that embedded code settles line by line like its host.
    @Test("Settles the finished lines of an open fence")
    func settlesFinishedLinesOfOpenFence() throws {
        let highlighter = try Highlighter()
        let source = "```swift\nlet value = 42\nlet next"
        let snapshot = try highlighter.highlight(source, as: .markdown)

        #expect(snapshot.stableUTF16Length == 24)
    }

    /// Verifies that an empty document reports an empty stable prefix.
    @Test("Reports zero for an empty document")
    func reportsZeroForEmptyDocument() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight("", as: .swift)

        #expect(snapshot.stableUTF16Length == 0)
    }

    /// Verifies that whitespace-only source settles completely.
    @Test("Settles whitespace-only source")
    func settlesWhitespaceOnlySource() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight("  \n\t\n", as: .swift)

        #expect(snapshot.stableUTF16Length == 5)
    }

    /// Verifies that sessions report the same boundary as one-shot
    /// highlighting.
    @Test("Matches one-shot stability after incremental appends")
    func matchesOneShotStabilityAfterIncrementalAppends() async throws {
        let highlighter = try Highlighter()
        let source = """
            import SwiftUI

            struct Reply: View {
                let value = 42
            }
            """
        let session = try highlighter.makeSession("", as: .swift)

        var appended = 0
        let units = Array(source.utf16)
        while appended < units.count {
            let upper = min(appended + 7, units.count)
            let chunk = String(
                decoding: units[appended..<upper],
                as: UTF16.self
            )
            try await session.replaceCharacters(
                in: UTF16Range(location: appended, length: 0),
                with: chunk
            )
            appended = upper
        }

        let sessionSnapshot = try await session.snapshot()
        let oneShot = try highlighter.highlight(source, as: .swift)

        #expect(
            sessionSnapshot.stableUTF16Length == oneShot.stableUTF16Length
        )
    }

    /// Verifies that hand-built snapshots clamp the supplied boundary.
    @Test("Clamps the public boundary to the text length")
    func clampsPublicBoundaryToTextLength() {
        let oversized = HighlightSnapshot(
            text: "abc",
            language: .swift,
            revision: 0,
            highlights: [],
            stableUTF16Length: 99
        )
        let negative = HighlightSnapshot(
            text: "abc",
            language: .swift,
            revision: 0,
            highlights: [],
            stableUTF16Length: -1
        )
        let unknown = HighlightSnapshot(
            text: "abc",
            language: .swift,
            revision: 0,
            highlights: []
        )
        let midSurrogate = HighlightSnapshot(
            text: "🚀x",
            language: .swift,
            revision: 0,
            highlights: [],
            stableUTF16Length: 1
        )

        #expect(oversized.stableUTF16Length == 3)
        #expect(negative.stableUTF16Length == 0)
        #expect(unknown.stableUTF16Length == nil)
        #expect(midSurrogate.stableUTF16Length == 0)
    }
}
