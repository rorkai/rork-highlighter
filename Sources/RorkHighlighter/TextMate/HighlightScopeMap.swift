/// Maps TextMate scopes to the highlight names that ``HighlightTheme`` styles.
///
/// A token takes the name of its innermost scope that has one. Rules match
/// whole dotted prefixes and the longest rule wins, so `string.regexp` can
/// name regular expressions while `string` names every other string. A rule
/// can also pass a scope through to the scopes around it, which lets the
/// quotes of a string take the string's name, or stop the search, which keeps
/// the code embedded in a Markdown fence from taking the fence's name.
struct HighlightScopeMap: Sendable {
    /// Describes what a scope contributes to its token's name.
    enum Resolution: Sendable, Equatable {
        /// Names the token with these components.
        case name([String])

        /// Leaves the name to the enclosing scopes.
        case inherit

        /// Leaves the token without a name.
        case stop
    }

    /// Remembers resolutions and names across the tokens of one document.
    ///
    /// Names are kept per scope node, so a token deep inside nested regions
    /// reuses the name of the first enclosing node already named instead of
    /// walking every enclosing scope again.
    struct Cache {
        /// Holds each scope name's resolution.
        fileprivate var resolutions: [String: Resolution] = [:]

        /// Holds each scope node's name, and the node so that its identifier
        /// stays unique while the cache lives.
        fileprivate var names: [ObjectIdentifier: (scopes: ScopeStack, name: [String]?)] = [:]
    }

    /// Holds the rules by dotted scope prefix.
    private let rules: [Substring: Resolution]

    /// Creates a map from rules keyed by dotted scope prefix.
    ///
    /// - Parameter rules: The resolution of each prefix. A name such as
    ///   `string.escape` becomes its dotted components.
    init(rules: [String: Resolution]) {
        self.rules = Dictionary(uniqueKeysWithValues: rules.map { (Substring($0.key), $0.value) })
    }

    /// Resolves one scope by its longest matching rule.
    ///
    /// Scopes that no rule covers, such as `meta.function`, inherit.
    ///
    /// - Parameter scopeName: The scope to resolve, such as
    ///   `entity.name.function.swift`.
    /// - Returns: The scope's resolution.
    func resolution(for scopeName: String) -> Resolution {
        var prefix = Substring(scopeName)
        while true {
            if let resolution = rules[prefix] {
                return resolution
            }
            guard let dot = prefix.lastIndex(of: ".") else {
                return .inherit
            }
            prefix = prefix[..<dot]
        }
    }

    /// Returns the name of a token from its scopes.
    ///
    /// - Parameters:
    ///   - scopes: The token's scopes, innermost first.
    ///   - cache: The resolutions and names found so far, which callers keep
    ///     for one document because the same scopes repeat on every line.
    /// - Returns: The name's components, or `nil` when the token has none.
    func name(for scopes: ScopeStack, cache: inout Cache) -> [String]? {
        var walked: [ScopeStack] = []
        var node: ScopeStack? = scopes
        var name: [String]?
        search: while let current = node {
            if let known = cache.names[ObjectIdentifier(current)] {
                name = known.name
                break
            }
            walked.append(current)
            let resolution: Resolution
            if let cached = cache.resolutions[current.scopeName] {
                resolution = cached
            } else {
                resolution = self.resolution(for: current.scopeName)
                cache.resolutions[current.scopeName] = resolution
            }
            switch resolution {
            case .name(let components):
                name = components
                break search
            case .stop:
                break search
            case .inherit:
                node = current.parent
            }
        }
        for scopes in walked {
            cache.names[ObjectIdentifier(scopes)] = (scopes, name)
        }
        return name
    }

    /// Holds the map that the bundled themes are written for.
    ///
    /// The names follow the Tree-sitter capture names that earlier versions
    /// of the package produced, so existing themes keep their colors.
    static let standard = HighlightScopeMap(
        rules: [
            "comment": named("comment"),
            "comment.block.documentation": named("comment.documentation"),

            "string": named("string"),
            "string.regexp": named("string.regexp"),
            "string.other.link": named("markup.link"),
            "constant.character.escape": named("string.escape"),
            "constant.other.placeholder": named("string.escape"),
            "constant.character": named("character"),
            "constant.numeric": named("number"),
            "constant.language": named("constant.builtin"),
            "constant.language.boolean": named("boolean"),
            "constant.language.null": named("constant.builtin"),
            "constant": named("constant"),
            "support.constant": named("constant.builtin"),

            "keyword": named("keyword"),
            "keyword.operator": named("operator"),
            "keyword.operator.new": named("keyword"),
            "keyword.operator.expression": named("keyword"),
            "keyword.operator.word": named("keyword"),
            "keyword.operator.type.annotation": named("punctuation.delimiter"),
            "keyword.other.unit": named("number"),
            "storage": named("keyword"),
            "storage.type.primitive": named("type.builtin"),
            "storage.type.built-in": named("type.builtin"),
            "storage.type.annotation": named("attribute"),
            "storage.modifier.attribute": named("attribute"),
            "storage.type.function.arrow": named("operator"),
            "punctuation.definition.annotation": named("attribute"),
            "punctuation.decorator": named("attribute"),
            "meta.decorator": named("attribute"),

            "entity.name.function": named("function"),
            "entity.name.function.decorator": named("attribute"),
            "support.function": named("function.builtin"),
            "meta.function-call.generic": named("function.call"),
            "entity.name.type": named("type"),
            "entity.name.class": named("type"),
            "entity.name.struct": named("type"),
            "entity.name.enum": named("type"),
            "entity.name.interface": named("type"),
            "entity.name.trait": named("type"),
            "entity.other.inherited-class": named("type"),
            "support.type": named("type.builtin"),
            "support.class": named("type"),
            "support.type.property-name": named("property"),
            "entity.name.namespace": named("namespace"),
            "entity.name.package": named("namespace"),
            "entity.name.module": named("namespace"),
            "entity.name.label": named("label"),
            "entity.name.tag": named("tag"),
            "entity.other.attribute-name": named("tag.attribute"),
            "entity.name.section": named("markup.heading"),

            "variable": named("variable"),
            "variable.parameter": named("variable.parameter"),
            "variable.language": named("variable.builtin"),
            "variable.other.property": named("variable.member"),
            "variable.other.object.property": named("variable.member"),
            "variable.other.member": named("variable.member"),
            "variable.other.enummember": named("variable.member"),
            "support.variable.property": named("variable.member"),
            "meta.object-literal.key": named("property"),
            "variable.object.property": named("property"),

            "support.type.property-name.json": named("string.special.key"),
            "punctuation.support.type.property-name": named("string.special.key"),
            "string.key.json5": named("string.special.key"),
            "constant.dec.numeric": named("number"),
            "constant.hex.numeric": named("number"),
            "entity.name.tag.yaml": named("property"),
            "variable.other.key.toml": named("property"),
            "entity.name.section.toml": named("type"),
            "keyword.other.definition.ini": named("property"),

            "punctuation": named("punctuation.delimiter"),
            "punctuation.section": named("punctuation.bracket"),
            "punctuation.brackets": named("punctuation.bracket"),
            "punctuation.parenthesis": named("punctuation.bracket"),
            "meta.brace": named("punctuation.bracket"),
            "punctuation.definition": .inherit,
            "punctuation.whitespace": .inherit,
            "punctuation.definition.arguments": named("punctuation.bracket"),
            "punctuation.definition.array": named("punctuation.bracket"),
            "punctuation.definition.binding-pattern": named("punctuation.bracket"),
            "punctuation.definition.block": named("punctuation.bracket"),
            "punctuation.definition.dictionary": named("punctuation.bracket"),
            "punctuation.definition.parameters": named("punctuation.bracket"),
            "punctuation.definition.type": named("punctuation.bracket"),
            "punctuation.definition.typeparameters": named("punctuation.bracket"),
            "punctuation.definition.tag": named("tag.delimiter"),
            "punctuation.definition.template-expression": named("punctuation.special"),
            "punctuation.section.embedded": named("punctuation.special"),
            "punctuation.definition.list": named("punctuation.special"),
            "punctuation.definition.quote": named("punctuation.special"),

            "markup.heading": named("markup.heading"),
            "markup.bold": named("markup.strong"),
            "markup.italic": named("markup.italic"),
            "markup.strikethrough": named("markup.strikethrough"),
            "markup.underline": named("markup.underline"),
            "markup.underline.link": named("markup.link.url"),
            "markup.inline.raw": named("markup.raw"),
            "markup.raw": named("markup.raw"),
            "markup.fenced_code": named("markup.raw.block"),
            "markup.quote": named("markup.quote"),

            "invalid": named("error"),
            "meta.embedded": .stop,
            "meta.template.expression": .stop,
            "source": .stop,
            "text": .stop,
        ]
    )

    /// Returns a resolution that names tokens.
    ///
    /// - Parameter name: The dotted highlight name.
    /// - Returns: The resolution.
    private static func named(_ name: String) -> Resolution {
        .name(name.split(separator: ".").map(String.init))
    }
}
