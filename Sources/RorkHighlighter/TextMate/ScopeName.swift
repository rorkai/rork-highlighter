/// Holds a rule's `name` or `contentName`, which may refer to captured text.
///
/// Names such as `entity.name.tag.$1` or `${1:/downcase}` take part of the
/// matched text, so they resolve per match.
struct ScopeNameTemplate: Sendable {
    /// Holds the name as written in the grammar.
    let template: String

    /// Records whether the name refers to captures and must be resolved.
    let hasCaptureReferences: Bool

    /// Creates a template, treating an empty name as absent the way
    /// JavaScript's truth test does.
    ///
    /// - Parameter name: The name from the grammar.
    init?(_ name: String?) {
        guard let name, !name.isEmpty else {
            return nil
        }
        template = name
        hasCaptureReferences = Self.firstReference(in: Array(name.utf8), from: 0) != nil
    }

    /// Returns the scope name for one match.
    ///
    /// Each reference takes the captured text without leading periods and
    /// optionally changes its case. A reference to a group beyond the match
    /// stays as written.
    ///
    /// - Parameters:
    ///   - line: The UTF-8 text the captures refer to, or `nil` when no match
    ///     is available.
    ///   - captures: The match and its groups.
    /// - Returns: The resolved scope name.
    func resolve(in line: [UInt8]?, captures: [CaptureRange]?) -> String {
        guard hasCaptureReferences, let line, let captures else {
            return template
        }
        let bytes = Array(template.utf8)
        var output: [UInt8] = []
        var copied = 0
        var searchFrom = 0
        while let reference = Self.firstReference(in: bytes, from: searchFrom) {
            output.append(contentsOf: bytes[copied..<reference.range.lowerBound])
            if reference.group < captures.count {
                var text = Substring(captures[reference.group].text(in: line))
                while text.first == "." {
                    text = text.dropFirst()
                }
                switch reference.command {
                case .downcase:
                    output.append(contentsOf: text.lowercased().utf8)
                case .upcase:
                    output.append(contentsOf: text.uppercased().utf8)
                case nil:
                    output.append(contentsOf: text.utf8)
                }
            } else {
                output.append(contentsOf: bytes[reference.range])
            }
            copied = reference.range.upperBound
            searchFrom = reference.range.upperBound
        }
        output.append(contentsOf: bytes[copied...])
        return String(decoding: output, as: UTF8.self)
    }

    /// Names the case change a reference applies.
    private enum Command {
        /// Converts the captured text to lowercase.
        case downcase

        /// Converts the captured text to uppercase.
        case upcase
    }

    /// Locates one capture reference inside a name.
    private struct Reference {
        /// Holds the byte range of the whole reference.
        let range: Range<Int>

        /// Holds the referenced group number.
        let group: Int

        /// Holds the optional case change.
        let command: Command?
    }

    /// Finds the next `$n` or `${n:/command}` reference.
    ///
    /// - Parameters:
    ///   - bytes: The name's UTF-8 bytes.
    ///   - start: The offset to search from.
    /// - Returns: The next reference, or `nil` when none remains.
    private static func firstReference(in bytes: [UInt8], from start: Int) -> Reference? {
        var index = start
        while index < bytes.count {
            guard bytes[index] == UInt8(ascii: "$"), index + 1 < bytes.count else {
                index += 1
                continue
            }
            if let (group, end) = digits(in: bytes, from: index + 1) {
                return Reference(range: index..<end, group: group, command: nil)
            }
            if bytes[index + 1] == UInt8(ascii: "{"),
                let (group, afterDigits) = digits(in: bytes, from: index + 2),
                afterDigits + 1 < bytes.count,
                bytes[afterDigits] == UInt8(ascii: ":"),
                bytes[afterDigits + 1] == UInt8(ascii: "/")
            {
                for (name, command) in [("downcase", Command.downcase), ("upcase", .upcase)] {
                    let nameBytes = Array(name.utf8)
                    let nameStart = afterDigits + 2
                    let nameEnd = nameStart + nameBytes.count
                    if nameEnd < bytes.count,
                        Array(bytes[nameStart..<nameEnd]) == nameBytes,
                        bytes[nameEnd] == UInt8(ascii: "}")
                    {
                        return Reference(
                            range: index..<(nameEnd + 1),
                            group: group,
                            command: command
                        )
                    }
                }
            }
            index += 1
        }
        return nil
    }

    /// Reads a run of decimal digits.
    ///
    /// - Parameters:
    ///   - bytes: The name's UTF-8 bytes.
    ///   - start: The offset of the first digit.
    /// - Returns: The number and the offset after it, or `nil` when no digit
    ///   starts at `start`.
    private static func digits(in bytes: [UInt8], from start: Int) -> (Int, Int)? {
        var index = start
        var value = 0
        while index < bytes.count,
            bytes[index] >= UInt8(ascii: "0"),
            bytes[index] <= UInt8(ascii: "9")
        {
            value = value &* 10 &+ Int(bytes[index] - UInt8(ascii: "0"))
            index += 1
        }
        return index > start ? (value, index) : nil
    }
}
