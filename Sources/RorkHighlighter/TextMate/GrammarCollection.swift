/// Serves a fixed set of grammars by scope name.
///
/// A grammar injects itself into a document when its `injectTo` list names
/// the document's root scope or one of its dotted prefixes. Shiki resolves
/// injections the same way, so grammars written for it behave alike here.
struct GrammarCollection: GrammarProvider {
    /// Holds the grammars by root scope.
    private let grammars: [String: RawGrammar]

    /// Holds the grammars that declare injection targets, in the order they
    /// were given.
    private let injectors: [RawGrammar]

    /// Creates a collection.
    ///
    /// - Parameter grammars: The grammars in priority order. A later grammar
    ///   with the same scope replaces an earlier one.
    init(_ grammars: [RawGrammar]) {
        var byScope: [String: RawGrammar] = [:]
        for grammar in grammars {
            byScope[grammar.scopeName] = grammar
        }
        self.grammars = byScope
        injectors = grammars.filter { !$0.injectTo.isEmpty && byScope[$0.scopeName] === $0 }
    }

    /// Returns the grammar registered for a scope name.
    ///
    /// - Parameter scopeName: A root scope such as `source.css`.
    /// - Returns: The grammar, or `nil` when none is registered.
    func grammar(forScope scopeName: String) -> RawGrammar? {
        grammars[scopeName]
    }

    /// Returns the grammars that inject themselves into a scope, shortest
    /// matching prefix first.
    ///
    /// - Parameter scopeName: The root scope of the document's grammar.
    /// - Returns: The injecting grammars' scope names.
    func injectionScopes(into scopeName: String) -> [String] {
        let parts = scopeName.split(separator: ".", omittingEmptySubsequences: false)
        var result: [String] = []
        for length in 1...max(parts.count, 1) {
            let prefix = parts.prefix(length).joined(separator: ".")
            for injector in injectors where injector.injectTo.contains(prefix) {
                result.append(injector.scopeName)
            }
        }
        return result
    }
}
