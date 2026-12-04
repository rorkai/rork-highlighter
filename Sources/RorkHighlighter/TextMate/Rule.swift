/// Identifies the shape of a compiled grammar rule.
enum RuleKind: Sendable {
    /// Assigns scopes to one capture group and may tokenize its text again.
    case capture

    /// Matches a single pattern within one line.
    case match

    /// Groups other rules without matching anything itself.
    case includeOnly

    /// Opens a region at `begin` that lasts until `end` matches.
    case beginEnd

    /// Opens a region at `begin` that lasts while each new line matches
    /// `while`.
    case beginWhile
}

/// Holds one grammar rule after includes are resolved.
///
/// A rule is immutable once the grammar finishes compiling. Scanners for its
/// patterns compile lazily and live in the owning grammar's cache.
final class Rule: Sendable {
    /// Identifies the rule within its grammar.
    let id: Int

    /// Describes how the rule matches.
    let kind: RuleKind

    /// Holds the scope name of the whole match or region.
    let name: ScopeNameTemplate?

    /// Holds the scope name of a region's content or a capture's
    /// retokenized text.
    let contentName: ScopeNameTemplate?

    /// Holds the `match` or `begin` pattern.
    let pattern: RegexSource?

    /// Holds the `end` or `while` pattern.
    let closingPattern: RegexSource?

    /// Holds the captures of `match` or `begin` by ascending group.
    let captures: [(group: Int, rule: Rule)]

    /// Holds the captures of `end` or `while` by ascending group.
    let closingCaptures: [(group: Int, rule: Rule)]

    /// Holds the nested rules in priority order.
    let patterns: [Int]

    /// Records whether some nested patterns referred to missing rules.
    let hasMissingPatterns: Bool

    /// Records whether `end` is tried after the nested patterns.
    let applyEndPatternLast: Bool

    /// Identifies the rule that tokenizes a capture's text again, or zero.
    let retokenizeRuleID: Int

    /// Creates a rule.
    ///
    /// - Parameters:
    ///   - id: The rule's identifier.
    ///   - kind: How the rule matches.
    ///   - name: The scope name of the match or region.
    ///   - contentName: The scope name of the content.
    ///   - pattern: The `match` or `begin` pattern.
    ///   - closingPattern: The `end` or `while` pattern.
    ///   - captures: The captures of `match` or `begin`.
    ///   - closingCaptures: The captures of `end` or `while`.
    ///   - patterns: The nested rules.
    ///   - hasMissingPatterns: Whether nested references were missing.
    ///   - applyEndPatternLast: Whether `end` is tried last.
    ///   - retokenizeRuleID: The rule that tokenizes a capture again.
    init(
        id: Int,
        kind: RuleKind,
        name: ScopeNameTemplate? = nil,
        contentName: ScopeNameTemplate? = nil,
        pattern: RegexSource? = nil,
        closingPattern: RegexSource? = nil,
        captures: [(group: Int, rule: Rule)] = [],
        closingCaptures: [(group: Int, rule: Rule)] = [],
        patterns: [Int] = [],
        hasMissingPatterns: Bool = false,
        applyEndPatternLast: Bool = false,
        retokenizeRuleID: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.contentName = contentName
        self.pattern = pattern
        self.closingPattern = closingPattern
        self.captures = captures
        self.closingCaptures = closingCaptures
        self.patterns = patterns
        self.hasMissingPatterns = hasMissingPatterns
        self.applyEndPatternLast = applyEndPatternLast
        self.retokenizeRuleID = retokenizeRuleID
    }

    /// Reports whether a reference to the rule should be dropped because
    /// everything it would contain is missing.
    var isEmptyBecauseOfMissingPatterns: Bool {
        switch kind {
        case .includeOnly, .beginEnd, .beginWhile:
            hasMissingPatterns && patterns.isEmpty
        case .capture, .match:
            false
        }
    }

    /// Identifies an `end` pattern in a compiled scanner.
    static let endRuleID = -1

    /// Identifies a `while` pattern in a compiled scanner.
    static let whileRuleID = -2
}

/// Pairs a compiled scanner with the rule that each of its patterns stands
/// for.
final class CompiledScanner: Sendable {
    /// Holds the compiled patterns.
    let scanner: RegexScanner

    /// Holds the rule identifier of each pattern, including the end and
    /// while sentinels.
    let ruleIDs: [Int]

    /// Compiles a list of patterns.
    ///
    /// - Parameters:
    ///   - sources: The pattern sources in priority order.
    ///   - ruleIDs: The rule each pattern stands for.
    /// - Throws: ``TextMateError/invalidPattern(pattern:message:)`` when a
    ///   pattern does not compile.
    init(sources: [String], ruleIDs: [Int]) throws(TextMateError) {
        do {
            scanner = try RegexScanner(patterns: sources)
        } catch {
            throw TextMateError.invalidPattern(
                pattern: error.pattern,
                message: error.message
            )
        }
        self.ruleIDs = ruleIDs
    }

    /// Finds the leftmost match among the scanner's patterns.
    ///
    /// - Parameters:
    ///   - subject: The line to search.
    ///   - position: The UTF-8 offset where matches may begin.
    /// - Returns: The matching rule and its captures, or `nil`.
    func findNextMatch(
        in subject: ScannerSubject,
        from position: Int
    ) -> (ruleID: Int, captures: [CaptureRange])? {
        guard let match = scanner.findNextMatch(in: subject, from: position) else {
            return nil
        }
        return (ruleIDs[match.patternIndex], match.captures)
    }
}
