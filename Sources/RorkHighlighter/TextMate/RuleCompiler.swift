/// Supplies raw grammars by scope name and the grammars injected into a
/// scope.
protocol GrammarProvider: Sendable {
    /// Returns the grammar registered for a scope name.
    ///
    /// - Parameter scopeName: A root scope such as `source.css`.
    /// - Returns: The grammar, or `nil` when none is registered.
    /// - Throws: ``TextMateError`` when a grammar is registered for the
    ///   scope but cannot be read, so that a language never compiles
    ///   silently without it.
    func grammar(forScope scopeName: String) throws(TextMateError) -> RawGrammar?

    /// Returns the scopes of grammars that inject themselves into a scope.
    ///
    /// - Parameter scopeName: The root scope of the document's grammar.
    /// - Returns: The injecting grammars' scope names in registration order.
    func injectionScopes(into scopeName: String) -> [String]
}

/// Describes one injection that applies while tokenizing a document.
struct Injection: Sendable {
    /// Decides whether the injection applies at a scope path.
    let selector: ScopeSelector

    /// Orders injections, with -1 before ordinary rules and 1 after them.
    let priority: Int

    /// Identifies the rule whose patterns the injection adds.
    let ruleID: Int
}

/// Copies of one grammar that take part in compiling a root grammar.
///
/// The reference engine clones every grammar it loads and remembers
/// compiled rules on the cloned objects. Each copy therefore compiles its
/// rules separately, and `$base` inside an embedded grammar refers to the
/// root grammar that embedded it.
private final class GrammarInstance {
    /// Holds the grammar this copy was made from.
    let raw: RawGrammar

    /// Holds the synthetic rule that `$self` resolves to.
    let selfRule: RawRule

    /// Holds the repository with `$self` and `$base` entries.
    var repository = Repository(entries: [:])

    /// Creates a copy and its repository.
    ///
    /// - Parameters:
    ///   - raw: The grammar to copy.
    ///   - base: The rule `$base` resolves to, or `nil` for the copy's own
    ///     `$self`.
    init(raw: RawGrammar, base: RuleReference?) {
        self.raw = raw
        self.selfRule = RawRule(
            name: raw.scopeName,
            patterns: raw.topLevelRule.patterns
        )
        var entries: [String: RuleReference] = [:]
        for (key, rule) in raw.topLevelRule.repository ?? [:] {
            entries[key] = RuleReference(instance: self, rule: rule)
        }
        let selfReference = RuleReference(instance: self, rule: selfRule)
        entries["$self"] = selfReference
        entries["$base"] = base ?? selfReference
        repository = Repository(entries: entries)
    }
}

/// Names a raw rule inside one grammar copy.
private struct RuleReference {
    /// Holds the grammar copy the rule belongs to.
    let instance: GrammarInstance

    /// Holds the raw rule.
    let rule: RawRule

    /// Identifies the reference for compiled-rule memoization.
    var key: RuleKey {
        RuleKey(
            instance: ObjectIdentifier(instance),
            rule: ObjectIdentifier(rule)
        )
    }
}

/// Identifies a raw rule within a grammar copy.
private struct RuleKey: Hashable {
    /// Identifies the grammar copy.
    let instance: ObjectIdentifier

    /// Identifies the raw rule object.
    let rule: ObjectIdentifier
}

/// Maps repository names to rules while patterns compile.
private struct Repository {
    /// Holds the named rules, including `$self` and `$base`.
    var entries: [String: RuleReference]

    /// Returns a repository extended by a rule-local repository.
    ///
    /// - Parameter local: The local entries, which replace inherited ones.
    /// - Returns: The merged repository.
    func merging(_ local: [String: RuleReference]) -> Repository {
        Repository(entries: entries.merging(local) { _, new in new })
    }
}

/// Classifies an `include` reference.
private enum IncludeReference {
    /// Refers to the root grammar through `$base`.
    case base

    /// Refers to the current grammar through `$self`.
    case selfReference

    /// Refers to a repository entry with `#name`.
    case relative(String)

    /// Refers to another grammar's top level.
    case topLevel(String)

    /// Refers to a repository entry of another grammar with `scope#name`.
    case topLevelRepository(String, String)

    /// Parses an include string.
    ///
    /// - Parameter include: The reference as written in the grammar.
    init(_ include: String) {
        if include == "$base" {
            self = .base
        } else if include == "$self" {
            self = .selfReference
        } else if let separator = include.firstIndex(of: "#") {
            let name = String(include[include.index(after: separator)...])
            if separator == include.startIndex {
                self = .relative(name)
            } else if name.isEmpty {
                // vscode-textmate 9.4.0 treats an empty name after `#` as
                // absent and includes the grammar's top level (2026-12-02).
                self = .topLevel(String(include[..<separator]))
            } else {
                self = .topLevelRepository(String(include[..<separator]), name)
            }
        } else {
            self = .topLevel(include)
        }
    }
}

/// Compiles the rules reachable from a root grammar and its injections.
///
/// The compiler mirrors the reference engine's rule factory step by step,
/// including the order in which rules receive identifiers, because that
/// order decides which empty references are dropped.
struct RuleCompiler {
    /// Supplies the grammars that includes refer to.
    private let provider: any GrammarProvider

    /// Holds compiled rules by identifier, with a placeholder at zero.
    private(set) var rules: [Rule?] = [nil]

    /// Remembers the identifier assigned to each raw rule.
    private var compiledRuleIDs: [RuleKey: Int] = [:]

    /// Holds the copies of grammars loaded through includes, by scope.
    private var includedGrammars: [String: GrammarInstance] = [:]

    /// Holds every grammar copy so that their repositories can be released.
    private var instances: [GrammarInstance] = []

    /// Creates a compiler.
    ///
    /// - Parameter provider: The source of included grammars.
    init(provider: any GrammarProvider) {
        self.provider = provider
    }

    /// Compiles a root grammar, then collects its injections.
    ///
    /// - Parameter root: The document's grammar.
    /// - Returns: The root rule and the injections sorted by priority.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    mutating func compileRoot(
        _ root: RawGrammar
    ) throws(TextMateError) -> (rootRuleID: Int, injections: [Injection]) {
        let rootInstance = GrammarInstance(raw: root, base: nil)
        instances.append(rootInstance)
        defer {
            // A grammar copy's repository refers back to the copy, so the
            // cycle is broken once compiled rules no longer need it.
            for instance in instances {
                instance.repository = Repository(entries: [:])
            }
        }
        let rootRuleID = try compiledRuleID(
            for: RuleReference(instance: rootInstance, rule: rootInstance.selfRule),
            repository: rootInstance.repository
        )

        var injections: [(order: Int, injection: Injection)] = []
        func collect(
            _ selector: String,
            _ reference: RuleReference,
            _ repository: Repository
        ) throws(TextMateError) {
            let ruleID = try compiledRuleID(for: reference, repository: repository)
            for (matcher, priority) in ScopeSelector.parseList(selector) {
                injections.append(
                    (
                        injections.count,
                        Injection(selector: matcher, priority: priority, ruleID: ruleID)
                    )
                )
            }
        }
        for (selector, rule) in root.injections {
            try collect(
                selector,
                RuleReference(instance: rootInstance, rule: rule),
                rootInstance.repository
            )
        }
        for scopeName in provider.injectionScopes(into: root.scopeName) {
            guard let instance = try externalGrammar(scopeName, repository: nil),
                let selector = instance.raw.injectionSelector
            else {
                continue
            }
            try collect(
                selector,
                RuleReference(instance: instance, rule: instance.raw.topLevelRule),
                instance.repository
            )
        }

        injections.sort {
            ($0.injection.priority, $0.order) < ($1.injection.priority, $1.order)
        }
        return (rootRuleID, injections.map(\.injection))
    }

    /// Returns the copy of a grammar used for includes, loading it once.
    ///
    /// - Parameters:
    ///   - scopeName: The grammar's root scope.
    ///   - repository: The including repository, whose `$base` the copy
    ///     inherits.
    /// - Returns: The grammar copy, or `nil` when no grammar is registered.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    private mutating func externalGrammar(
        _ scopeName: String,
        repository: Repository?
    ) throws(TextMateError) -> GrammarInstance? {
        if let instance = includedGrammars[scopeName] {
            return instance
        }
        guard let raw = try provider.grammar(forScope: scopeName) else {
            return nil
        }
        let instance = GrammarInstance(raw: raw, base: repository?.entries["$base"])
        includedGrammars[scopeName] = instance
        instances.append(instance)
        return instance
    }

    /// Assigns an identifier to a rule and compiles it on first use.
    ///
    /// - Parameters:
    ///   - reference: The raw rule and the grammar copy it belongs to.
    ///   - repository: The repository its includes resolve against.
    /// - Returns: The rule's identifier.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    private mutating func compiledRuleID(
        for reference: RuleReference,
        repository: Repository
    ) throws(TextMateError) -> Int {
        let key = reference.key
        if let id = compiledRuleIDs[key] {
            return id
        }
        let id = rules.count
        rules.append(nil)
        compiledRuleIDs[key] = id
        rules[id] = try makeRule(id: id, reference: reference, repository: repository)
        return id
    }

    /// Builds a rule whose identifier is already registered.
    ///
    /// - Parameters:
    ///   - id: The rule's identifier.
    ///   - reference: The raw rule and its grammar copy.
    ///   - repository: The repository its includes resolve against.
    /// - Returns: The compiled rule.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    private mutating func makeRule(
        id: Int,
        reference: RuleReference,
        repository: Repository
    ) throws(TextMateError) -> Rule {
        let raw = reference.rule
        let instance = reference.instance

        if let match = raw.match, !match.isEmpty {
            return Rule(
                id: id,
                kind: .match,
                name: ScopeNameTemplate(raw.name),
                pattern: RegexSource(match, ruleID: id),
                captures: try compileCaptures(raw.captures, instance, repository)
            )
        }

        guard let begin = raw.begin else {
            var repository = repository
            if raw === instance.raw.topLevelRule {
                repository = repository.merging(instance.repository.entries)
            } else if let local = raw.repository {
                repository = repository.merging(
                    local.mapValues { RuleReference(instance: instance, rule: $0) }
                )
            }
            var patterns = raw.patterns
            if patterns == nil, let include = raw.include, !include.isEmpty {
                patterns = [RawRule(include: include)]
            }
            let compiled = try compilePatterns(patterns, instance, repository)
            return Rule(
                id: id,
                kind: .includeOnly,
                name: ScopeNameTemplate(raw.name),
                contentName: ScopeNameTemplate(raw.contentName),
                patterns: compiled.ids,
                hasMissingPatterns: compiled.hasMissingPatterns
            )
        }

        if let whilePattern = raw.whilePattern, !whilePattern.isEmpty {
            let beginCaptures = try compileCaptures(
                raw.beginCaptures ?? raw.captures,
                instance,
                repository
            )
            let whileCaptures = try compileCaptures(
                raw.whileCaptures ?? raw.captures,
                instance,
                repository
            )
            let compiled = try compilePatterns(raw.patterns, instance, repository)
            return Rule(
                id: id,
                kind: .beginWhile,
                name: ScopeNameTemplate(raw.name),
                contentName: ScopeNameTemplate(raw.contentName),
                pattern: RegexSource(begin, ruleID: id),
                closingPattern: RegexSource(whilePattern, ruleID: Rule.whileRuleID),
                captures: beginCaptures,
                closingCaptures: whileCaptures,
                patterns: compiled.ids,
                hasMissingPatterns: compiled.hasMissingPatterns
            )
        }

        let beginCaptures = try compileCaptures(
            raw.beginCaptures ?? raw.captures,
            instance,
            repository
        )
        let endCaptures = try compileCaptures(
            raw.endCaptures ?? raw.captures,
            instance,
            repository
        )
        let compiled = try compilePatterns(raw.patterns, instance, repository)
        return Rule(
            id: id,
            kind: .beginEnd,
            name: ScopeNameTemplate(raw.name),
            contentName: ScopeNameTemplate(raw.contentName),
            pattern: RegexSource(begin, ruleID: id),
            closingPattern: RegexSource(raw.end ?? "", ruleID: Rule.endRuleID),
            captures: beginCaptures,
            closingCaptures: endCaptures,
            patterns: compiled.ids,
            hasMissingPatterns: compiled.hasMissingPatterns,
            applyEndPatternLast: raw.applyEndPatternLast
        )
    }

    /// Compiles a capture map into rules indexed by group.
    ///
    /// - Parameters:
    ///   - captures: The raw captures, or `nil` when the key is absent.
    ///   - instance: The grammar copy the captures belong to.
    ///   - repository: The repository capture patterns resolve against.
    /// - Returns: The rules by ascending group. A grammar can name any group
    ///   number, so the rules are kept sparse rather than one per group.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    private mutating func compileCaptures(
        _ captures: RawCaptures?,
        _ instance: GrammarInstance,
        _ repository: Repository
    ) throws(TextMateError) -> [(group: Int, rule: Rule)] {
        guard let captures else {
            return []
        }
        var result: [Int: Rule] = [:]
        for (group, raw) in captures.entries {
            var retokenizeRuleID = 0
            if raw.patterns != nil {
                retokenizeRuleID = try compiledRuleID(
                    for: RuleReference(instance: instance, rule: raw),
                    repository: repository
                )
            }
            let id = rules.count
            let rule = Rule(
                id: id,
                kind: .capture,
                name: ScopeNameTemplate(raw.name),
                contentName: ScopeNameTemplate(raw.contentName),
                retokenizeRuleID: retokenizeRuleID
            )
            rules.append(rule)
            result[group] = rule
        }
        return result.map { (group: $0.key, rule: $0.value) }.sorted { $0.group < $1.group }
    }

    /// Resolves and compiles a list of nested patterns.
    ///
    /// - Parameters:
    ///   - patterns: The raw patterns, or `nil` when the key is absent.
    ///   - instance: The grammar copy the patterns belong to.
    ///   - repository: The repository includes resolve against.
    /// - Returns: The compiled rule identifiers and whether any reference was
    ///   dropped.
    /// - Throws: ``TextMateError`` when an included grammar cannot be read.
    private mutating func compilePatterns(
        _ patterns: [RawRule]?,
        _ instance: GrammarInstance,
        _ repository: Repository
    ) throws(TextMateError) -> (ids: [Int], hasMissingPatterns: Bool) {
        guard let patterns else {
            return ([], false)
        }
        var ids: [Int] = []
        for pattern in patterns {
            var ruleID: Int?
            if let include = pattern.include, !include.isEmpty {
                switch IncludeReference(include) {
                case .base, .selfReference:
                    if let target = repository.entries[include] {
                        ruleID = try compiledRuleID(for: target, repository: repository)
                    }
                case .relative(let name):
                    if let target = repository.entries[name] {
                        ruleID = try compiledRuleID(for: target, repository: repository)
                    }
                case .topLevel(let scopeName):
                    if let external = try externalGrammar(scopeName, repository: repository) {
                        ruleID = try compiledRuleID(
                            for: RuleReference(instance: external, rule: external.selfRule),
                            repository: external.repository
                        )
                    }
                case .topLevelRepository(let scopeName, let name):
                    if let external = try externalGrammar(scopeName, repository: repository),
                        let target = external.repository.entries[name]
                    {
                        ruleID = try compiledRuleID(for: target, repository: external.repository)
                    }
                }
            } else {
                ruleID = try compiledRuleID(
                    for: RuleReference(instance: instance, rule: pattern),
                    repository: repository
                )
            }

            guard let ruleID else {
                continue
            }
            if let rule = rules[ruleID], rule.isEmptyBecauseOfMissingPatterns {
                continue
            }
            ids.append(ruleID)
        }
        return (ids, patterns.count != ids.count)
    }
}
