/// Holds one grammar pattern after the rewrites TextMate engines apply
/// before compiling it.
///
/// The reference engine rewrites `\z` into an equivalent that ignores the
/// line feed it appends to every line, disables `\A` and `\G` where they
/// cannot match, and substitutes text captured by `begin` into `end` and
/// `while` patterns that refer back to it.
struct RegexSource: Sendable {
    /// Holds the pattern after the `\z` rewrite.
    let source: String

    /// Identifies the rule the pattern belongs to, or a sentinel for `end`
    /// and `while` patterns.
    let ruleID: Int

    /// Records whether the pattern contains `\A` or `\G`.
    let hasAnchor: Bool

    /// Records whether the pattern refers back to `begin` captures.
    let hasBackReferences: Bool

    /// Creates a pattern and applies the rewrites that do not depend on a
    /// line.
    ///
    /// - Parameters:
    ///   - pattern: The pattern as written in the grammar.
    ///   - ruleID: The rule the pattern belongs to.
    init(_ pattern: String, ruleID: Int) {
        let bytes = Array(pattern.utf8)
        var output: [UInt8] = []
        var lastCopied = 0
        var hasAnchor = false
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "\\"), index + 1 < bytes.count {
                let next = bytes[index + 1]
                if next == UInt8(ascii: "z") {
                    output.append(contentsOf: bytes[lastCopied..<index])
                    output.append(contentsOf: Self.endOfLineReplacement)
                    lastCopied = index + 2
                } else if next == UInt8(ascii: "A") || next == UInt8(ascii: "G") {
                    hasAnchor = true
                }
                index += 1
            }
            index += 1
        }

        if lastCopied == 0 {
            source = pattern
        } else {
            output.append(contentsOf: bytes[lastCopied...])
            source = String(decoding: output, as: UTF8.self)
        }
        self.ruleID = ruleID
        self.hasAnchor = hasAnchor
        self.hasBackReferences = Self.containsBackReference(source)
    }

    /// Creates a copy with a different source and the original anchor flag.
    ///
    /// The reference engine keeps the anchor flag of the original `end` or
    /// `while` pattern when it substitutes captured text, and captured text
    /// is escaped, so it cannot add anchors.
    ///
    /// - Parameter source: The pattern with back-references resolved.
    /// - Returns: The resolved pattern.
    func replacingSource(with source: String) -> RegexSource {
        RegexSource(
            source: source,
            ruleID: ruleID,
            hasAnchor: hasAnchor,
            hasBackReferences: hasBackReferences
        )
    }

    /// Creates a pattern from already rewritten fields.
    ///
    /// - Parameters:
    ///   - source: The rewritten pattern.
    ///   - ruleID: The rule the pattern belongs to.
    ///   - hasAnchor: Whether the pattern contains `\A` or `\G`.
    ///   - hasBackReferences: Whether the pattern refers to `begin` captures.
    private init(
        source: String,
        ruleID: Int,
        hasAnchor: Bool,
        hasBackReferences: Bool
    ) {
        self.source = source
        self.ruleID = ruleID
        self.hasAnchor = hasAnchor
        self.hasBackReferences = hasBackReferences
    }

    /// Returns the pattern with `\A` and `\G` disabled where they cannot
    /// match.
    ///
    /// A disabled anchor becomes an escaped U+FFFF, which never occurs in
    /// source text, so the alternative containing it never matches.
    ///
    /// - Parameters:
    ///   - allowA: Whether the search starts on the document's first line.
    ///   - allowG: Whether the search starts where the previous match ended.
    /// - Returns: The pattern to compile for that situation.
    func resolvingAnchors(allowA: Bool, allowG: Bool) -> String {
        guard hasAnchor, !(allowA && allowG) else {
            return source
        }
        var output: [UInt8] = []
        let bytes = Array(source.utf8)
        output.reserveCapacity(bytes.count + 4)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            output.append(byte)
            if byte == UInt8(ascii: "\\"), index + 1 < bytes.count {
                let next = bytes[index + 1]
                if (next == UInt8(ascii: "A") && !allowA)
                    || (next == UInt8(ascii: "G") && !allowG)
                {
                    output.append(contentsOf: Self.disabledAnchor)
                } else {
                    output.append(next)
                }
                index += 1
            }
            index += 1
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Substitutes text captured by `begin` for each back-reference.
    ///
    /// The scan matches a backslash followed by digits anywhere, including
    /// after another backslash, because the reference engine scans the same
    /// way. A group that captured nothing contributes an empty string.
    ///
    /// - Parameters:
    ///   - line: The UTF-8 line the `begin` pattern matched.
    ///   - captures: The `begin` match and its groups.
    /// - Returns: The pattern with captured text escaped and substituted.
    func resolvingBackReferences(
        in line: [UInt8],
        captures: [CaptureRange]
    ) -> String {
        let bytes = Array(source.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "\\"),
                index + 1 < bytes.count,
                Self.isDigit(bytes[index + 1])
            {
                var end = index + 1
                var group = 0
                while end < bytes.count, Self.isDigit(bytes[end]) {
                    group = Self.appendingDigit(bytes[end], to: group)
                    end += 1
                }
                if group < captures.count {
                    let captured = captures[group].text(in: line)
                    output.append(contentsOf: Self.escape(captured).utf8)
                }
                index = end
                continue
            }
            output.append(bytes[index])
            index += 1
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Escapes text so that a pattern matches it literally.
    ///
    /// The escaped set is the one vscode-textmate 9.4.0 escapes
    /// (2026-12-02). Other characters, including whitespace and `#`, stay as
    /// they are, so an extended-mode `end` pattern ignores captured spaces
    /// exactly as the reference engine does.
    ///
    /// - Parameter text: The captured text.
    /// - Returns: The text with each special character preceded by a
    ///   backslash.
    static func escape(_ text: String) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            if specialCharacters.contains(scalar) {
                output.append("\\")
            }
            output.unicodeScalars.append(scalar)
        }
        return output
    }

    /// Adds one decimal digit to a group number, saturating instead of
    /// wrapping so that an oversized number stays out of range.
    ///
    /// - Parameters:
    ///   - digit: An ASCII digit.
    ///   - value: The number parsed so far.
    /// - Returns: The extended number, or `Int.max` once it no longer fits.
    static func appendingDigit(_ digit: UInt8, to value: Int) -> Int {
        let (shifted, shiftOverflow) = value.multipliedReportingOverflow(by: 10)
        let (sum, sumOverflow) = shifted.addingReportingOverflow(
            Int(digit - UInt8(ascii: "0"))
        )
        return shiftOverflow || sumOverflow ? Int.max : sum
    }

    /// Reports whether a pattern contains a backslash followed by a digit.
    ///
    /// - Parameter source: The pattern to inspect.
    /// - Returns: `true` when the pattern refers back to captures.
    private static func containsBackReference(_ source: String) -> Bool {
        var previousWasBackslash = false
        for byte in source.utf8 {
            if previousWasBackslash, isDigit(byte) {
                return true
            }
            previousWasBackslash = byte == UInt8(ascii: "\\")
        }
        return false
    }

    /// Reports whether a byte is an ASCII digit.
    ///
    /// - Parameter byte: The byte to classify.
    /// - Returns: `true` for `0` through `9`.
    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    /// Lists the characters vscode-textmate 9.4.0 escapes in captured text.
    private static let specialCharacters: Set<Unicode.Scalar> = [
        "\\", "|", "(", "[", "{", "}", "]", ")", ".", "?", "*", "+", "^", "$",
    ]

    /// Holds the replacement for `\z`, which must not match before the line
    /// feed the engine appends to each line.
    private static let endOfLineReplacement = Array(#"$(?!\n)(?<!\n)"#.utf8)

    /// Holds the UTF-8 encoding of U+FFFF, which replaces a disabled anchor
    /// letter after its backslash.
    private static let disabledAnchor: [UInt8] = [0xEF, 0xBF, 0xBF]
}

/// Reads the text a capture group matched.
extension CaptureRange {
    /// Returns the captured text, or an empty string for a group that did
    /// not participate.
    ///
    /// - Parameter line: The UTF-8 line the capture refers to.
    /// - Returns: The captured text.
    func text(in line: [UInt8]) -> String {
        guard start >= 0, end > start, end <= line.count else {
            return ""
        }
        return String(decoding: line[start..<end], as: UTF8.self)
    }
}
