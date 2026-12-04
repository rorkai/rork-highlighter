/// Holds the scope path of a token as a linked list from the innermost
/// scope outward.
///
/// Tokens share the nodes of their enclosing scopes, so pushing a scope
/// allocates one node and never copies the path.
final class ScopeStack: Sendable {
    /// Holds the enclosing scopes, or `nil` for the grammar's root scope.
    ///
    /// Only `deinit` writes it, and only on nodes nothing else references,
    /// so readers never race with the write.
    nonisolated(unsafe) private(set) var parent: ScopeStack?

    /// Holds the innermost scope name.
    let scopeName: String

    /// Creates a node.
    ///
    /// - Parameters:
    ///   - parent: The enclosing scopes.
    ///   - scopeName: The innermost scope name.
    init(parent: ScopeStack?, scopeName: String) {
        self.parent = parent
        self.scopeName = scopeName
    }

    /// Releases the enclosing scopes one at a time.
    ///
    /// A document can nest regions as deep as it likes, and releasing a long
    /// chain recursively would overflow the stack of a task's thread.
    deinit {
        guard var node = parent else {
            return
        }
        parent = nil
        while isKnownUniquelyReferenced(&node), let next = node.parent {
            node.parent = nil
            node = next
        }
    }

    /// Returns the path extended by a space-separated list of scopes.
    ///
    /// The list is split on single spaces and empty names are kept, as the
    /// reference engine does.
    ///
    /// - Parameter scopePath: The scopes to push, or `nil` to push nothing.
    /// - Returns: The extended path.
    func pushing(_ scopePath: String?) -> ScopeStack {
        guard let scopePath else {
            return self
        }
        guard scopePath.utf8.contains(UInt8(ascii: " ")) else {
            return ScopeStack(parent: self, scopeName: scopePath)
        }
        var result = self
        for scope in scopePath.split(separator: " ", omittingEmptySubsequences: false) {
            result = ScopeStack(parent: result, scopeName: String(scope))
        }
        return result
    }

    /// Returns the scope names from the root to the innermost scope.
    var scopeNames: [String] {
        var names: [String] = []
        var node: ScopeStack? = self
        while let current = node {
            names.append(current.scopeName)
            node = current.parent
        }
        return names.reversed()
    }

    /// Reports whether two paths contain the same scope names.
    ///
    /// - Parameters:
    ///   - lhs: One path.
    ///   - rhs: The other path.
    /// - Returns: `true` when both paths name the same scopes in order.
    static func haveSameScopes(_ lhs: ScopeStack?, _ rhs: ScopeStack?) -> Bool {
        var lhs = lhs
        var rhs = rhs
        while true {
            if lhs === rhs {
                return true
            }
            guard let left = lhs, let right = rhs,
                left.scopeName.utf8.elementsEqual(right.scopeName.utf8)
            else {
                return false
            }
            lhs = left.parent
            rhs = right.parent
        }
    }
}

/// Records the open regions at the end of a line so the next line can
/// continue from them.
///
/// The state is immutable and safe to keep for incremental tokenizing. A
/// line's tokens depend only on the line and the state before it.
final class StateStack: Sendable {
    /// Holds the enclosing regions, or `nil` for the root.
    ///
    /// Only `deinit` writes it, and only on nodes nothing else references,
    /// so readers never race with the write.
    nonisolated(unsafe) private(set) var parent: StateStack?

    /// Identifies the rule of the innermost open region.
    let ruleID: Int

    /// Holds the line position where the region opened, or -1 when it
    /// opened on an earlier line.
    let enterPosition: Int

    /// Holds the anchor position to restore when the region closes, or -1
    /// when it opened on an earlier line.
    let anchorPosition: Int

    /// Records whether `begin` matched through the end of its line, which
    /// lets `\G` match at the start of the next line.
    let beginRuleCapturedEOL: Bool

    /// Holds the `end` or `while` pattern with back-references resolved.
    let endRule: String?

    /// Holds the scopes including the region's `name`.
    let nameScopes: ScopeStack

    /// Holds the scopes including the region's `contentName`.
    let contentNameScopes: ScopeStack

    /// Holds the number of open regions including the root.
    let depth: Int

    /// Creates a state.
    ///
    /// - Parameters:
    ///   - parent: The enclosing regions.
    ///   - ruleID: The rule of the innermost region.
    ///   - enterPosition: The line position where the region opened.
    ///   - anchorPosition: The anchor position to restore on close.
    ///   - beginRuleCapturedEOL: Whether `begin` matched the line's end.
    ///   - endRule: The resolved `end` or `while` pattern.
    ///   - nameScopes: The scopes including `name`.
    ///   - contentNameScopes: The scopes including `contentName`.
    init(
        parent: StateStack?,
        ruleID: Int,
        enterPosition: Int,
        anchorPosition: Int,
        beginRuleCapturedEOL: Bool,
        endRule: String?,
        nameScopes: ScopeStack,
        contentNameScopes: ScopeStack
    ) {
        self.parent = parent
        self.ruleID = ruleID
        self.enterPosition = enterPosition
        self.anchorPosition = anchorPosition
        self.beginRuleCapturedEOL = beginRuleCapturedEOL
        self.endRule = endRule
        self.nameScopes = nameScopes
        self.contentNameScopes = contentNameScopes
        self.depth = (parent?.depth ?? 0) + 1
    }

    /// Releases the enclosing regions one at a time.
    ///
    /// A document can nest regions as deep as it likes, and releasing a long
    /// chain recursively would overflow the stack of a task's thread.
    deinit {
        guard var node = parent else {
            return
        }
        parent = nil
        while isKnownUniquelyReferenced(&node), let next = node.parent {
            node.parent = nil
            node = next
        }
    }

    /// Opens a nested region.
    ///
    /// - Parameters:
    ///   - ruleID: The rule of the new region.
    ///   - enterPosition: The line position where it opens.
    ///   - anchorPosition: The anchor position to restore on close.
    ///   - beginRuleCapturedEOL: Whether `begin` matched the line's end.
    ///   - endRule: The resolved `end` or `while` pattern.
    ///   - nameScopes: The scopes including `name`.
    ///   - contentNameScopes: The scopes including `contentName`.
    /// - Returns: The state with the new region innermost.
    func pushing(
        ruleID: Int,
        enterPosition: Int,
        anchorPosition: Int,
        beginRuleCapturedEOL: Bool,
        endRule: String?,
        nameScopes: ScopeStack,
        contentNameScopes: ScopeStack
    ) -> StateStack {
        StateStack(
            parent: self,
            ruleID: ruleID,
            enterPosition: enterPosition,
            anchorPosition: anchorPosition,
            beginRuleCapturedEOL: beginRuleCapturedEOL,
            endRule: endRule,
            nameScopes: nameScopes,
            contentNameScopes: contentNameScopes
        )
    }

    /// Returns the enclosing state, or this state when it is the root.
    var safelyPopped: StateStack {
        parent ?? self
    }

    /// Returns the state with a different content scope path.
    ///
    /// - Parameter scopes: The new content scopes.
    /// - Returns: The updated state, or this state when nothing changes.
    func replacingContentNameScopes(_ scopes: ScopeStack) -> StateStack {
        if contentNameScopes === scopes {
            return self
        }
        return StateStack(
            parent: parent,
            ruleID: ruleID,
            enterPosition: enterPosition,
            anchorPosition: anchorPosition,
            beginRuleCapturedEOL: beginRuleCapturedEOL,
            endRule: endRule,
            nameScopes: nameScopes,
            contentNameScopes: scopes
        )
    }

    /// Returns the state with a resolved `end` or `while` pattern.
    ///
    /// - Parameter endRule: The pattern with back-references resolved.
    /// - Returns: The updated state, or this state when nothing changes.
    func replacingEndRule(_ endRule: String) -> StateStack {
        if self.endRule?.utf8.elementsEqual(endRule.utf8) == true {
            return self
        }
        return StateStack(
            parent: parent,
            ruleID: ruleID,
            enterPosition: enterPosition,
            anchorPosition: anchorPosition,
            beginRuleCapturedEOL: beginRuleCapturedEOL,
            endRule: endRule,
            nameScopes: nameScopes,
            contentNameScopes: contentNameScopes
        )
    }

    /// Returns the state with line positions cleared for a new line.
    ///
    /// Positions only describe the line on which a region opened. The
    /// reference engine clears them in place, and this copy shares the
    /// outermost nodes that already have them cleared. It walks the chain in
    /// a loop because regions can nest deeper than a thread's stack allows.
    var resettingPositions: StateStack {
        var chain: [StateStack] = []
        var node: StateStack? = self
        while let current = node {
            chain.append(current)
            node = current.parent
        }
        var result: StateStack?
        var isShared = true
        for original in chain.reversed() {
            if isShared, original.enterPosition == -1, original.anchorPosition == -1 {
                result = original
                continue
            }
            isShared = false
            result = StateStack(
                parent: result,
                ruleID: original.ruleID,
                enterPosition: -1,
                anchorPosition: -1,
                beginRuleCapturedEOL: original.beginRuleCapturedEOL,
                endRule: original.endRule,
                nameScopes: original.nameScopes,
                contentNameScopes: original.contentNameScopes
            )
        }
        return result ?? self
    }

    /// Reports whether an enclosing region that opened at the same position
    /// uses the same rule as another state.
    ///
    /// - Parameter other: The state to compare with.
    /// - Returns: `true` when pushing `other` repeated an open region without
    ///   advancing.
    func hasSameRule(as other: StateStack) -> Bool {
        var node: StateStack? = self
        while let current = node, current.enterPosition == other.enterPosition {
            if current.ruleID == other.ruleID {
                return true
            }
            node = current.parent
        }
        return false
    }

    /// Reports whether two states continue the next line identically.
    ///
    /// Every open region must match in its rule, its resolved pattern,
    /// whether its `begin` reached the end of its line, and both of its scope
    /// paths. vscode-textmate 9.4.0 compares only the rules, the patterns and
    /// the innermost content scopes (`StateStackImpl._equals`, 2026-12-02),
    /// which lets an edit that changes only `\G` or a region's `name` keep
    /// stale tokens on later lines.
    ///
    /// - Parameter other: The state to compare with.
    /// - Returns: `true` when tokenizing a line after either state gives the
    ///   same tokens and the same next state.
    func isEquivalent(to other: StateStack) -> Bool {
        var lhs: StateStack? = self
        var rhs: StateStack? = other
        while true {
            if lhs === rhs {
                return true
            }
            guard let left = lhs, let right = rhs,
                left.depth == right.depth,
                left.ruleID == right.ruleID,
                left.beginRuleCapturedEOL == right.beginRuleCapturedEOL,
                Self.haveSameBytes(left.endRule, right.endRule),
                ScopeStack.haveSameScopes(left.nameScopes, right.nameScopes),
                ScopeStack.haveSameScopes(left.contentNameScopes, right.contentNameScopes)
            else {
                return false
            }
            lhs = left.parent
            rhs = right.parent
        }
    }

    /// Compares two optional patterns by their UTF-8 bytes.
    ///
    /// Patterns resolved from document text can differ only in Unicode
    /// normalization, which Swift's string equality ignores and Oniguruma
    /// does not.
    ///
    /// - Parameters:
    ///   - lhs: A pattern.
    ///   - rhs: Another pattern.
    /// - Returns: `true` when both are `nil` or have the same bytes.
    private static func haveSameBytes(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            true
        case let (lhs?, rhs?):
            lhs.utf8.elementsEqual(rhs.utf8)
        default:
            false
        }
    }
}
