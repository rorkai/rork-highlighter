/// Matches a scope path against a TextMate scope selector such as
/// `L:text.html.markdown -comment`.
///
/// The parser follows TextMate's reference engine, including its tolerance
/// of malformed selectors, so injections apply in the same places.
indirect enum ScopeSelector: Sendable {
    /// Requires every listed scope to appear in order along the path.
    case path([String])

    /// Requires the inner selector not to match.
    case negation(ScopeSelector?)

    /// Requires every inner selector to match.
    case conjunction([ScopeSelector])

    /// Requires at least one inner selector to match.
    case disjunction([ScopeSelector])

    /// Parses a selector list into its alternatives and their priorities.
    ///
    /// - Parameter source: The selector text.
    /// - Returns: Each comma-separated alternative with its priority, which
    ///   is -1 for `L:`, 1 for `R:`, and 0 otherwise.
    static func parseList(_ source: String) -> [(selector: ScopeSelector, priority: Int)] {
        var tokenizer = SelectorTokenizer(source)
        var results: [(selector: ScopeSelector, priority: Int)] = []
        var token = tokenizer.next()
        while let current = token {
            var priority = 0
            if current.count == 2, current.hasSuffix(":") {
                if current.hasPrefix("R") {
                    priority = 1
                } else if current.hasPrefix("L") {
                    priority = -1
                }
                token = tokenizer.next()
            }
            var parser = SelectorParser(tokenizer: tokenizer, token: token)
            let selector = parser.parseConjunction()
            tokenizer = parser.tokenizer
            token = parser.token
            results.append((selector, priority))
            guard token == "," else {
                break
            }
            token = tokenizer.next()
        }
        return results
    }

    /// Reports whether the selector matches a scope path.
    ///
    /// - Parameter scopes: The scope names from the root to the innermost.
    /// - Returns: `true` when the selector matches.
    func matches(_ scopes: [String]) -> Bool {
        switch self {
        case .path(let identifiers):
            return Self.matchesPath(identifiers, scopes)
        case .negation(let inner):
            guard let inner else {
                return false
            }
            return !inner.matches(scopes)
        case .conjunction(let selectors):
            return selectors.allSatisfy { $0.matches(scopes) }
        case .disjunction(let selectors):
            return selectors.contains { $0.matches(scopes) }
        }
    }

    /// Reports whether identifiers appear in order along a scope path.
    ///
    /// - Parameters:
    ///   - identifiers: The selector's scope prefixes.
    ///   - scopes: The scope path from the root to the innermost scope.
    /// - Returns: `true` when each identifier matches a later scope than the
    ///   previous one.
    private static func matchesPath(_ identifiers: [String], _ scopes: [String]) -> Bool {
        guard scopes.count >= identifiers.count else {
            return false
        }
        var nextIndex = 0
        for identifier in identifiers {
            var found = false
            while nextIndex < scopes.count {
                let scope = scopes[nextIndex]
                nextIndex += 1
                if scopeMatches(scope, identifier) {
                    found = true
                    break
                }
            }
            if !found {
                return false
            }
        }
        return true
    }

    /// Reports whether a scope equals a selector identifier or extends it by
    /// whole dotted components.
    ///
    /// - Parameters:
    ///   - scope: The scope from the path.
    ///   - identifier: The selector's scope prefix.
    /// - Returns: `true` when the scope matches.
    private static func scopeMatches(_ scope: String, _ identifier: String) -> Bool {
        guard !scope.isEmpty else {
            return false
        }
        if scope == identifier {
            return true
        }
        let scopeBytes = scope.utf8
        let identifierBytes = identifier.utf8
        guard scopeBytes.count > identifierBytes.count,
            scopeBytes.starts(with: identifierBytes)
        else {
            return false
        }
        let separator = scopeBytes.index(scopeBytes.startIndex, offsetBy: identifierBytes.count)
        return scopeBytes[separator] == UInt8(ascii: ".")
    }
}

/// Splits a selector into the tokens of the reference engine's grammar.
private struct SelectorTokenizer {
    /// Holds the selector's UTF-8 bytes.
    let bytes: [UInt8]

    /// Holds the offset of the next unread byte.
    var offset = 0

    /// Creates a tokenizer for a selector.
    ///
    /// - Parameter source: The selector text.
    init(_ source: String) {
        bytes = Array(source.utf8)
    }

    /// Returns the next token, skipping text that forms no token.
    ///
    /// - Returns: A priority prefix, an identifier, punctuation, or `nil` at
    ///   the end.
    mutating func next() -> String? {
        while offset < bytes.count {
            let byte = bytes[offset]
            if (byte == UInt8(ascii: "L") || byte == UInt8(ascii: "R")),
                offset + 1 < bytes.count,
                bytes[offset + 1] == UInt8(ascii: ":")
            {
                offset += 2
                return String(decoding: [byte, UInt8(ascii: ":")], as: UTF8.self)
            }
            if Self.isIdentifierStart(byte) {
                let start = offset
                offset += 1
                while offset < bytes.count, Self.isIdentifierContinuation(bytes[offset]) {
                    offset += 1
                }
                return String(decoding: bytes[start..<offset], as: UTF8.self)
            }
            if byte == UInt8(ascii: ",") || byte == UInt8(ascii: "|")
                || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "(")
                || byte == UInt8(ascii: ")")
            {
                offset += 1
                return String(decoding: [byte], as: UTF8.self)
            }
            offset += 1
        }
        return nil
    }

    /// Reports whether a byte can start an identifier.
    ///
    /// - Parameter byte: The byte to classify.
    /// - Returns: `true` for word characters, periods, and colons.
    static func isIdentifierStart(_ byte: UInt8) -> Bool {
        isWordByte(byte) || byte == UInt8(ascii: ".") || byte == UInt8(ascii: ":")
    }

    /// Reports whether a byte can continue an identifier.
    ///
    /// - Parameter byte: The byte to classify.
    /// - Returns: `true` for identifier starts and hyphens.
    static func isIdentifierContinuation(_ byte: UInt8) -> Bool {
        isIdentifierStart(byte) || byte == UInt8(ascii: "-")
    }

    /// Reports whether JavaScript's `\w` matches a byte.
    ///
    /// - Parameter byte: The byte to classify.
    /// - Returns: `true` for ASCII letters, digits, and underscores.
    static func isWordByte(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
            || byte == UInt8(ascii: "_")
    }
}

/// Parses selector tokens with the reference engine's precedence.
private struct SelectorParser {
    /// Supplies the remaining tokens.
    var tokenizer: SelectorTokenizer

    /// Holds the current token.
    var token: String?

    /// Reports whether a token is an identifier.
    ///
    /// - Parameter token: The token to classify.
    /// - Returns: `true` when the token contains a word character, period,
    ///   or colon.
    private static func isIdentifier(_ token: String?) -> Bool {
        guard let token else {
            return false
        }
        return token.utf8.contains { SelectorTokenizer.isIdentifierStart($0) }
    }

    /// Parses a sequence of operands that must all match.
    ///
    /// - Returns: The conjunction of the parsed operands.
    mutating func parseConjunction() -> ScopeSelector {
        var selectors: [ScopeSelector] = []
        while let selector = parseOperand() {
            selectors.append(selector)
        }
        return .conjunction(selectors)
    }

    /// Parses one operand.
    ///
    /// - Returns: The operand, or `nil` when the current token starts none.
    private mutating func parseOperand() -> ScopeSelector? {
        if token == "-" {
            token = tokenizer.next()
            return .negation(parseOperand())
        }
        if token == "(" {
            token = tokenizer.next()
            let inner = parseInnerExpression()
            if token == ")" {
                token = tokenizer.next()
            }
            return inner
        }
        if Self.isIdentifier(token) {
            var identifiers: [String] = []
            while Self.isIdentifier(token), let identifier = token {
                identifiers.append(identifier)
                token = tokenizer.next()
            }
            return .path(identifiers)
        }
        return nil
    }

    /// Parses alternatives separated by `|` or `,` inside parentheses.
    ///
    /// - Returns: The disjunction of the parsed alternatives.
    private mutating func parseInnerExpression() -> ScopeSelector {
        var selectors: [ScopeSelector] = []
        while true {
            selectors.append(parseConjunction())
            guard token == "|" || token == "," else {
                break
            }
            while token == "|" || token == "," {
                token = tokenizer.next()
            }
        }
        return .disjunction(selectors)
    }
}
