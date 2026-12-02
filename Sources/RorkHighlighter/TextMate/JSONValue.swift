/// Represents a parsed JSON document while keeping object keys in order.
///
/// TextMate engines read grammars through JavaScript's property order. The
/// order of injection selectors decides which injection wins a tie, so the
/// grammar parser must not lose it the way dictionary-based decoders do.
enum JSONValue: Sendable {
    /// Represents `null`.
    case null

    /// Represents `true` or `false`.
    case bool(Bool)

    /// Represents any JSON number.
    case number(Double)

    /// Represents a string after escape sequences are decoded.
    case string(String)

    /// Represents an array in source order.
    case array([JSONValue])

    /// Represents an object as key and value pairs in source order.
    ///
    /// Duplicate keys stay in the list. Readers that build dictionaries keep
    /// the last value, as JavaScript does.
    case object([(key: String, value: JSONValue)])

    /// Returns the string payload, or `nil` for other kinds of value.
    var stringValue: String? {
        if case .string(let value) = self {
            return value
        }
        return nil
    }

    /// Returns the array payload, or `nil` for other kinds of value.
    var arrayValue: [JSONValue]? {
        if case .array(let value) = self {
            return value
        }
        return nil
    }

    /// Returns the object members, or `nil` for other kinds of value.
    var objectMembers: [(key: String, value: JSONValue)]? {
        if case .object(let value) = self {
            return value
        }
        return nil
    }

    /// Reports whether JavaScript would treat the value as true in a
    /// condition.
    var isTruthy: Bool {
        switch self {
        case .null:
            false
        case .bool(let value):
            value
        case .number(let value):
            value != 0 && !value.isNaN
        case .string(let value):
            !value.isEmpty
        case .array, .object:
            true
        }
    }

    /// Parses a complete JSON document from UTF-8 bytes.
    ///
    /// - Parameter bytes: The document's UTF-8 encoding.
    /// - Returns: The parsed value.
    /// - Throws: ``JSONParsingError`` when the bytes are not valid JSON.
    static func parse(
        _ bytes: some Collection<UInt8>
    ) throws(JSONParsingError) -> JSONValue {
        var parser = JSONParser(bytes: Array(bytes))
        return try parser.parseDocument()
    }
}

/// Describes malformed JSON and the byte offset where parsing stopped.
struct JSONParsingError: Error, Equatable, Sendable {
    /// Holds the UTF-8 offset of the unexpected input.
    let offset: Int

    /// Holds a short explanation of the problem.
    let message: String
}

/// Reads JSON with a recursive descent over UTF-8 bytes.
private struct JSONParser {
    /// Holds the document being parsed.
    let bytes: [UInt8]

    /// Holds the offset of the next unread byte.
    var offset = 0

    /// Parses one value and rejects anything but whitespace after it.
    ///
    /// - Returns: The document's root value.
    /// - Throws: ``JSONParsingError`` when the document is malformed.
    mutating func parseDocument() throws(JSONParsingError) -> JSONValue {
        let value = try parseValue()
        skipWhitespace()
        guard offset == bytes.count else {
            throw error("Unexpected content after the root value.")
        }
        return value
    }

    /// Parses the value that starts at the current offset.
    ///
    /// - Returns: The parsed value.
    /// - Throws: ``JSONParsingError`` when the value is malformed.
    private mutating func parseValue() throws(JSONParsingError) -> JSONValue {
        skipWhitespace()
        guard offset < bytes.count else {
            throw error("Unexpected end of input.")
        }
        switch bytes[offset] {
        case UInt8(ascii: "{"):
            return try parseObject()
        case UInt8(ascii: "["):
            return try parseArray()
        case UInt8(ascii: "\""):
            return .string(try parseString())
        case UInt8(ascii: "t"):
            try expect("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expect("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expect("null")
            return .null
        default:
            return .number(try parseNumber())
        }
    }

    /// Orders object members the way `JSON.parse` builds a JavaScript
    /// object.
    ///
    /// The reference engine reads grammars as JavaScript objects, and the
    /// order of `injections` decides which of two equal matches wins. A
    /// repeated key keeps its first position and takes its last value. Keys
    /// that are array indices come first in numeric order, then the other
    /// keys in the order they first appear. Keys compare by their exact
    /// UTF-8 bytes, as JavaScript compares code units.
    ///
    /// - Parameter members: The members in source order.
    /// - Returns: The members in JavaScript property order.
    static func javaScriptOrder(
        _ members: [(key: String, value: JSONValue)]
    ) -> [(key: String, value: JSONValue)] {
        var positions: [[UInt8]: Int] = [:]
        var unique: [(key: String, value: JSONValue)] = []
        for member in members {
            let bytes = Array(member.key.utf8)
            if let position = positions[bytes] {
                unique[position].value = member.value
            } else {
                positions[bytes] = unique.count
                unique.append(member)
            }
        }
        let indices = unique.compactMap { member in
            arrayIndex(member.key).map { (index: $0, member: member) }
        }
        let others = unique.filter { arrayIndex($0.key) == nil }
        return indices.sorted { $0.index < $1.index }.map(\.member) + others
    }

    /// Reads a key that JavaScript treats as an array index.
    ///
    /// - Parameter key: An object key.
    /// - Returns: The index for a canonical decimal number below 2³² − 1, or
    ///   `nil` for any other key.
    private static func arrayIndex(_ key: String) -> UInt32? {
        guard let value = UInt32(key), value < UInt32.max, String(value) == key else {
            return nil
        }
        return value
    }

    /// Parses an object and orders its members as a JavaScript object
    /// would.
    ///
    /// - Returns: The parsed object.
    /// - Throws: ``JSONParsingError`` when the object is malformed.
    private mutating func parseObject() throws(JSONParsingError) -> JSONValue {
        offset += 1
        var members: [(key: String, value: JSONValue)] = []
        skipWhitespace()
        if offset < bytes.count, bytes[offset] == UInt8(ascii: "}") {
            offset += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard offset < bytes.count, bytes[offset] == UInt8(ascii: "\"") else {
                throw error("Expected an object key.")
            }
            let key = try parseString()
            skipWhitespace()
            guard offset < bytes.count, bytes[offset] == UInt8(ascii: ":") else {
                throw error("Expected a colon after an object key.")
            }
            offset += 1
            let value = try parseValue()
            members.append((key, value))
            skipWhitespace()
            guard offset < bytes.count else {
                throw error("Unexpected end of input in an object.")
            }
            if bytes[offset] == UInt8(ascii: ",") {
                offset += 1
            } else if bytes[offset] == UInt8(ascii: "}") {
                offset += 1
                return .object(Self.javaScriptOrder(members))
            } else {
                throw error("Expected a comma or a closing brace.")
            }
        }
    }

    /// Parses an array.
    ///
    /// - Returns: The parsed array.
    /// - Throws: ``JSONParsingError`` when the array is malformed.
    private mutating func parseArray() throws(JSONParsingError) -> JSONValue {
        offset += 1
        var elements: [JSONValue] = []
        skipWhitespace()
        if offset < bytes.count, bytes[offset] == UInt8(ascii: "]") {
            offset += 1
            return .array(elements)
        }
        while true {
            elements.append(try parseValue())
            skipWhitespace()
            guard offset < bytes.count else {
                throw error("Unexpected end of input in an array.")
            }
            if bytes[offset] == UInt8(ascii: ",") {
                offset += 1
            } else if bytes[offset] == UInt8(ascii: "]") {
                offset += 1
                return .array(elements)
            } else {
                throw error("Expected a comma or a closing bracket.")
            }
        }
    }

    /// Parses a string and decodes its escape sequences.
    ///
    /// - Returns: The decoded string.
    /// - Throws: ``JSONParsingError`` when the string is malformed.
    private mutating func parseString() throws(JSONParsingError) -> String {
        offset += 1
        var output: [UInt8] = []
        var runStart = offset
        while offset < bytes.count {
            let byte = bytes[offset]
            if byte == UInt8(ascii: "\"") {
                output.append(contentsOf: bytes[runStart..<offset])
                offset += 1
                return String(decoding: output, as: UTF8.self)
            }
            if byte == UInt8(ascii: "\\") {
                output.append(contentsOf: bytes[runStart..<offset])
                offset += 1
                try appendEscape(to: &output)
                runStart = offset
                continue
            }
            if byte < 0x20 {
                throw error("Unescaped control character in string.")
            }
            offset += 1
        }
        throw error("Unterminated string.")
    }

    /// Decodes the escape sequence after a backslash.
    ///
    /// - Parameter output: The UTF-8 buffer receiving the decoded character.
    /// - Throws: ``JSONParsingError`` when the escape is malformed.
    private mutating func appendEscape(
        to output: inout [UInt8]
    ) throws(JSONParsingError) {
        guard offset < bytes.count else {
            throw error("Unterminated escape sequence.")
        }
        let escaped = bytes[offset]
        offset += 1
        switch escaped {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"):
            output.append(escaped)
        case UInt8(ascii: "b"):
            output.append(0x08)
        case UInt8(ascii: "f"):
            output.append(0x0C)
        case UInt8(ascii: "n"):
            output.append(0x0A)
        case UInt8(ascii: "r"):
            output.append(0x0D)
        case UInt8(ascii: "t"):
            output.append(0x09)
        case UInt8(ascii: "u"):
            var scalar = try parseHexQuad()
            if (0xD800...0xDBFF).contains(scalar),
                offset + 1 < bytes.count,
                bytes[offset] == UInt8(ascii: "\\"),
                bytes[offset + 1] == UInt8(ascii: "u")
            {
                let mark = offset
                offset += 2
                let low = try parseHexQuad()
                if (0xDC00...0xDFFF).contains(low) {
                    scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                } else {
                    offset = mark
                }
            }
            let decoded = Unicode.Scalar(scalar) ?? "\u{FFFD}"
            output.append(contentsOf: String(Character(decoded)).utf8)
        default:
            throw error("Invalid escape sequence.")
        }
    }

    /// Parses the four hexadecimal digits of a `\u` escape.
    ///
    /// - Returns: The UTF-16 code unit the digits encode.
    /// - Throws: ``JSONParsingError`` when a digit is missing or invalid.
    private mutating func parseHexQuad() throws(JSONParsingError) -> UInt32 {
        guard offset + 4 <= bytes.count else {
            throw error("Incomplete Unicode escape.")
        }
        var value: UInt32 = 0
        for _ in 0..<4 {
            let byte = bytes[offset]
            let digit: UInt32
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                digit = UInt32(byte - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"):
                digit = UInt32(byte - UInt8(ascii: "a") + 10)
            case UInt8(ascii: "A")...UInt8(ascii: "F"):
                digit = UInt32(byte - UInt8(ascii: "A") + 10)
            default:
                throw error("Invalid Unicode escape.")
            }
            value = value * 16 + digit
            offset += 1
        }
        return value
    }

    /// Parses a number.
    ///
    /// - Returns: The number's value.
    /// - Throws: ``JSONParsingError`` when no number starts at the offset.
    private mutating func parseNumber() throws(JSONParsingError) -> Double {
        let start = offset
        while offset < bytes.count, Self.isNumberByte(bytes[offset]) {
            offset += 1
        }
        guard offset > start,
            let value = Double(String(decoding: bytes[start..<offset], as: UTF8.self))
        else {
            throw error("Invalid value.")
        }
        return value
    }

    /// Reports whether a byte can appear inside a JSON number.
    ///
    /// - Parameter byte: The byte to classify.
    /// - Returns: `true` for digits, signs, the decimal point, and exponents.
    private static func isNumberByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"),
            UInt8(ascii: "+"), UInt8(ascii: "."), UInt8(ascii: "e"),
            UInt8(ascii: "E"):
            true
        default:
            false
        }
    }

    /// Consumes a keyword such as `true`.
    ///
    /// - Parameter keyword: The expected ASCII spelling.
    /// - Throws: ``JSONParsingError`` when the input differs.
    private mutating func expect(_ keyword: StaticString) throws(JSONParsingError) {
        let length = keyword.utf8CodeUnitCount
        guard offset + length <= bytes.count else {
            throw error("Invalid literal.")
        }
        let expected = UnsafeBufferPointer(
            start: keyword.utf8Start,
            count: length
        )
        guard bytes[offset..<(offset + length)].elementsEqual(expected) else {
            throw error("Invalid literal.")
        }
        offset += length
    }

    /// Skips insignificant whitespace.
    private mutating func skipWhitespace() {
        while offset < bytes.count {
            switch bytes[offset] {
            case 0x20, 0x09, 0x0A, 0x0D:
                offset += 1
            default:
                return
            }
        }
    }

    /// Creates an error at the current offset.
    ///
    /// - Parameter message: The explanation to report.
    /// - Returns: An error that callers throw.
    private func error(_ message: String) -> JSONParsingError {
        JSONParsingError(offset: offset, message: message)
    }
}
