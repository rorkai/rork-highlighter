/// Holds one rule of a TextMate grammar exactly as the grammar file wrote it.
///
/// Rules are reference types because the rule compiler, like TextMate's
/// reference engine, remembers compiled rules by the identity of the object
/// they came from. A rule reachable through two includes compiles once.
final class RawRule: Sendable {
    /// Holds the `include` reference, such as `#strings` or `source.css`.
    let include: String?

    /// Holds the scope name assigned to the whole match or region.
    let name: String?

    /// Holds the scope name assigned between a region's begin and end.
    let contentName: String?

    /// Holds the single-line `match` pattern.
    let match: String?

    /// Holds the `begin` pattern of a region.
    let begin: String?

    /// Holds the `end` pattern of a region.
    let end: String?

    /// Holds the `while` pattern of a region that continues line by line.
    let whilePattern: String?

    /// Holds the captures applied to `match` or to every region pattern.
    let captures: RawCaptures?

    /// Holds the captures applied to `begin`.
    let beginCaptures: RawCaptures?

    /// Holds the captures applied to `end`.
    let endCaptures: RawCaptures?

    /// Holds the captures applied to `while`.
    let whileCaptures: RawCaptures?

    /// Holds the nested patterns, or `nil` when the key is absent.
    let patterns: [RawRule]?

    /// Holds the rule-local repository, or `nil` when the key is absent.
    let repository: [String: RawRule]?

    /// Records whether the `end` pattern is tried after nested patterns.
    let applyEndPatternLast: Bool

    /// Creates a rule from its fields.
    ///
    /// - Parameters:
    ///   - include: The `include` reference.
    ///   - name: The scope name of the match or region.
    ///   - contentName: The scope name of a region's content.
    ///   - match: The single-line pattern.
    ///   - begin: The region's opening pattern.
    ///   - end: The region's closing pattern.
    ///   - whilePattern: The region's continuation pattern.
    ///   - captures: The shared captures.
    ///   - beginCaptures: The captures of `begin`.
    ///   - endCaptures: The captures of `end`.
    ///   - whileCaptures: The captures of `while`.
    ///   - patterns: The nested patterns.
    ///   - repository: The rule-local repository.
    ///   - applyEndPatternLast: Whether `end` is tried last.
    init(
        include: String? = nil,
        name: String? = nil,
        contentName: String? = nil,
        match: String? = nil,
        begin: String? = nil,
        end: String? = nil,
        whilePattern: String? = nil,
        captures: RawCaptures? = nil,
        beginCaptures: RawCaptures? = nil,
        endCaptures: RawCaptures? = nil,
        whileCaptures: RawCaptures? = nil,
        patterns: [RawRule]? = nil,
        repository: [String: RawRule]? = nil,
        applyEndPatternLast: Bool = false
    ) {
        self.include = include
        self.name = name
        self.contentName = contentName
        self.match = match
        self.begin = begin
        self.end = end
        self.whilePattern = whilePattern
        self.captures = captures
        self.beginCaptures = beginCaptures
        self.endCaptures = endCaptures
        self.whileCaptures = whileCaptures
        self.patterns = patterns
        self.repository = repository
        self.applyEndPatternLast = applyEndPatternLast
    }

    /// Reads a rule from a parsed JSON object.
    ///
    /// Values of an unexpected type count as absent, and strings that
    /// JavaScript treats as false count as absent where the reference engine
    /// tests them for truth.
    ///
    /// - Parameter members: The JSON object's members in source order.
    convenience init(members: [(key: String, value: JSONValue)]) {
        var include: String?
        var name: String?
        var contentName: String?
        var match: String?
        var begin: String?
        var end: String?
        var whilePattern: String?
        var captures: RawCaptures?
        var beginCaptures: RawCaptures?
        var endCaptures: RawCaptures?
        var whileCaptures: RawCaptures?
        var patterns: [RawRule]?
        var repository: [String: RawRule]?
        var applyEndPatternLast = false

        for (key, value) in members {
            switch key {
            case "include":
                include = value.stringValue
            case "name":
                name = value.stringValue
            case "contentName":
                contentName = value.stringValue
            case "match":
                match = value.stringValue
            case "begin":
                begin = value.stringValue
            case "end":
                end = value.stringValue
            case "while":
                whilePattern = value.stringValue
            case "captures":
                captures = RawCaptures(value)
            case "beginCaptures":
                beginCaptures = RawCaptures(value)
            case "endCaptures":
                endCaptures = RawCaptures(value)
            case "whileCaptures":
                whileCaptures = RawCaptures(value)
            case "patterns":
                patterns = value.arrayValue?.compactMap { element in
                    element.objectMembers.map(RawRule.init(members:))
                }
            case "repository":
                repository = RawRule.repository(from: value)
            case "applyEndPatternLast":
                applyEndPatternLast = value.isTruthy
            default:
                continue
            }
        }

        self.init(
            include: include,
            name: name,
            contentName: contentName,
            match: match,
            begin: begin,
            end: end,
            whilePattern: whilePattern,
            captures: captures,
            beginCaptures: beginCaptures,
            endCaptures: endCaptures,
            whileCaptures: whileCaptures,
            patterns: patterns,
            repository: repository,
            applyEndPatternLast: applyEndPatternLast
        )
    }

    /// Reads a repository object, keeping the last of any duplicate keys.
    ///
    /// - Parameter value: The parsed `repository` value.
    /// - Returns: The named rules, or `nil` when the value is not an object.
    static func repository(from value: JSONValue) -> [String: RawRule]? {
        guard let members = value.objectMembers else {
            return nil
        }
        var repository: [String: RawRule] = [:]
        repository.reserveCapacity(members.count)
        for (key, member) in members {
            if let ruleMembers = member.objectMembers {
                repository[key] = RawRule(members: ruleMembers)
            }
        }
        return repository
    }
}

/// Holds the capture rules of a pattern in the order the reference engine
/// visits them.
final class RawCaptures: Sendable {
    /// Holds each capture's group number and rule.
    ///
    /// JavaScript visits integer keys in ascending order and then the
    /// remaining keys in source order, and a later duplicate replaces an
    /// earlier one. Keys without a leading number never apply to a group.
    let entries: [(group: Int, rule: RawRule)]

    /// Reads captures from a JSON object or array.
    ///
    /// - Parameter value: The parsed captures value.
    init?(_ value: JSONValue) {
        let members: [(key: String, value: JSONValue)]
        if let objectMembers = value.objectMembers {
            members = objectMembers
        } else if let elements = value.arrayValue {
            members = elements.enumerated().map { (String($0.offset), $0.element) }
        } else {
            return nil
        }

        var canonical: [(group: Int, rule: RawRule)] = []
        var other: [(group: Int, rule: RawRule)] = []
        for (key, member) in members {
            guard let ruleMembers = member.objectMembers,
                let group = Self.leadingInteger(key)
            else {
                continue
            }
            let entry = (group: group, rule: RawRule(members: ruleMembers))
            if String(group) == key {
                canonical.append(entry)
            } else {
                other.append(entry)
            }
        }
        canonical.sort { $0.group < $1.group }
        entries = canonical + other
    }

    /// Returns the integer that JavaScript's `parseInt` reads from a key.
    ///
    /// - Parameter key: The capture key, normally a decimal group number.
    /// - Returns: The leading decimal number, or `nil` when there is none.
    private static func leadingInteger(_ key: String) -> Int? {
        let trimmed = key.drop { $0 == " " || $0 == "\t" || $0 == "\n" }
        let digits = trimmed.prefix { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }
}

/// Holds a TextMate grammar and the metadata used to inject it into others.
final class RawGrammar: Sendable {
    /// Holds the grammar's root scope, such as `source.swift`.
    let scopeName: String

    /// Holds the grammar's top-level object read as a rule.
    ///
    /// Injection grammars contribute their whole top level as one rule, the
    /// same way TextMate's reference engine treats them.
    let topLevelRule: RawRule

    /// Holds the injections the grammar declares for its own documents.
    let injections: [(selector: String, rule: RawRule)]

    /// Holds the selector that decides where this grammar is injected.
    let injectionSelector: String?

    /// Holds the root scopes that this grammar injects itself into.
    let injectTo: [String]

    /// Reads a grammar from the UTF-8 bytes of its JSON form.
    ///
    /// - Parameter data: The grammar's JSON document.
    /// - Throws: ``TextMateError`` when the document is not a grammar.
    convenience init(json data: some Collection<UInt8>) throws(TextMateError) {
        let document: JSONValue
        do {
            document = try JSONValue.parse(data)
        } catch {
            throw TextMateError.invalidGrammar(
                "The grammar is not valid JSON at byte \(error.offset). \(error.message)"
            )
        }
        try self.init(document: document)
    }

    /// Reads a grammar from a parsed JSON document.
    ///
    /// - Parameter document: The grammar's parsed JSON.
    /// - Throws: ``TextMateError`` when the document has no scope name.
    init(document: JSONValue) throws(TextMateError) {
        guard let members = document.objectMembers else {
            throw TextMateError.invalidGrammar("The grammar is not a JSON object.")
        }
        guard
            let scopeName = members.last(where: { $0.key == "scopeName" })?
                .value.stringValue
        else {
            throw TextMateError.invalidGrammar("The grammar has no scope name.")
        }

        self.scopeName = scopeName
        self.topLevelRule = RawRule(members: members)
        self.injections =
            members.last(where: { $0.key == "injections" })?.value.objectMembers?
            .compactMap { selector, value in
                value.objectMembers.map { (selector, RawRule(members: $0)) }
            } ?? []
        self.injectionSelector =
            members.last(where: { $0.key == "injectionSelector" })?.value.stringValue
        self.injectTo =
            members.last(where: { $0.key == "injectTo" })?.value.arrayValue?
            .compactMap(\.stringValue) ?? []
    }
}

/// Describes failures of the TextMate engine.
enum TextMateError: Error, Equatable, Sendable {
    /// A grammar document could not be read.
    case invalidGrammar(String)

    /// No grammar is registered for a requested scope.
    case unknownScope(String)

    /// A grammar pattern could not be compiled.
    case invalidPattern(pattern: String, message: String)

    /// The grammar pack resource is missing or malformed.
    case invalidPack(String)
}

/// Describes TextMate failures for people.
extension TextMateError {
    /// Holds a sentence that explains the failure.
    var message: String {
        switch self {
        case .invalidGrammar(let reason), .invalidPack(let reason):
            reason
        case .unknownScope(let scopeName):
            "No grammar provides the scope \(scopeName)."
        case .invalidPattern(let pattern, let message):
            "The pattern \(pattern) does not compile. \(message)"
        }
    }
}
