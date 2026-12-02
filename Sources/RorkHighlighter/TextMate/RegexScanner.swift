import COniguruma

/// Holds the UTF-8 text of one line while scanners search it.
///
/// Scanners remember their latest result for each pattern. The subject is a
/// reference type so that a scanner can tell a repeated search of the same
/// line from a search of another line with equal text.
final class ScannerSubject: Sendable {
    /// Holds the UTF-8 code units that patterns match against.
    let bytes: [UInt8]

    /// Creates a subject from UTF-8 code units.
    ///
    /// - Parameter bytes: The text to search, usually one line and its
    ///   trailing line feed.
    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Creates a subject from a string's UTF-8 view.
    ///
    /// - Parameter text: The text to search.
    convenience init(_ text: String) {
        self.init(bytes: Array(text.utf8))
    }
}

/// Locates one capture group of a match in UTF-8 code units.
struct CaptureRange: Hashable, Sendable {
    /// Holds the offset of the first byte, or -1 when the group did not
    /// participate in the match.
    let start: Int

    /// Holds the offset just past the last byte, or -1 when the group did
    /// not participate in the match.
    let end: Int

    /// Returns the number of captured bytes, which is zero for a group that
    /// did not participate.
    var length: Int {
        end - start
    }
}

/// Reports the earliest match a scanner found and the pattern that produced
/// it.
struct ScannerMatch: Hashable, Sendable {
    /// Identifies the matching pattern by its position in the scanner.
    let patternIndex: Int

    /// Holds the whole match followed by every capture group.
    let captures: [CaptureRange]
}

/// Searches one line for the earliest match among an ordered list of
/// patterns.
///
/// TextMate engines ask, at every position of a line, which of a rule's
/// patterns matches first. The answer is the leftmost match, and the earlier
/// pattern wins a tie. A pattern's previous result stays valid while it
/// starts at or after the new position, so the scanner reuses it instead of
/// searching again, the same way TextMate's reference engine does. Patterns
/// that use `\G` depend on the start position and are always searched.
///
/// A scanner is safe to share across tasks. A lock serializes searches,
/// because the result cache and Oniguruma's match region are mutable.
final class RegexScanner: @unchecked Sendable {
    /// Remembers what one pattern returned for the current subject.
    private struct CachedResult {
        /// Holds the position the search started from.
        let position: Int

        /// Holds the match, or `nil` when the pattern did not match.
        let captures: [CaptureRange]?
    }

    /// Holds the scanner's mutable search state.
    private struct SearchState {
        /// Points to the region Oniguruma fills during each search.
        let region: UnsafeMutablePointer<OnigRegion>

        /// Holds the subject that the cached results belong to.
        var subject: ScannerSubject?

        /// Holds each pattern's latest result for ``subject``.
        var results: [CachedResult?]
    }

    /// Holds the compiled patterns in priority order.
    private let regexes: [OnigRegex]

    /// Records which patterns contain `\G` and must never reuse a result.
    private let dependsOnStartPosition: [Bool]

    /// Guards the region and the cached results.
    private let state: LockedValue<SearchState>

    /// Compiles every pattern of a scanner.
    ///
    /// - Parameter patterns: The pattern sources in priority order.
    /// - Throws: ``RegexCompilationError`` for the first pattern that
    ///   Oniguruma rejects.
    init(patterns: [String]) throws(RegexCompilationError) {
        var regexes: [OnigRegex] = []
        regexes.reserveCapacity(patterns.count)
        do {
            for pattern in patterns {
                regexes.append(try Oniguruma.compile(pattern))
            }
        } catch {
            for regex in regexes {
                onig_free(regex)
            }
            throw error
        }

        guard let region = onig_region_new() else {
            for regex in regexes {
                onig_free(regex)
            }
            throw RegexCompilationError(
                pattern: "",
                message: "Oniguruma could not allocate a match region."
            )
        }

        self.regexes = regexes
        self.dependsOnStartPosition = patterns.map { $0.contains("\\G") }
        self.state = LockedValue(
            SearchState(
                region: region,
                subject: nil,
                results: Array(repeating: nil, count: patterns.count)
            )
        )
    }

    /// Frees the compiled patterns and the match region.
    deinit {
        for regex in regexes {
            onig_free(regex)
        }
        state.withLock { state in
            onig_region_free(state.region, 1)
        }
    }

    /// Returns the number of patterns the scanner searches.
    var patternCount: Int {
        regexes.count
    }

    /// Finds the leftmost match at or after a position.
    ///
    /// - Parameters:
    ///   - subject: The line to search.
    ///   - position: The UTF-8 offset where matches may begin.
    /// - Returns: The leftmost match, preferring the earlier pattern on a
    ///   tie, or `nil` when no pattern matches.
    func findNextMatch(
        in subject: ScannerSubject,
        from position: Int
    ) -> ScannerMatch? {
        state.withLock { state in
            if state.subject !== subject {
                state.subject = subject
                for index in state.results.indices {
                    state.results[index] = nil
                }
            }

            var bestMatch: ScannerMatch?
            var bestStart = Int.max
            for index in regexes.indices {
                let captures: [CaptureRange]?
                if !dependsOnStartPosition[index],
                    let cached = state.results[index],
                    cached.position <= position,
                    (cached.captures.map { $0[0].start >= position } ?? true)
                {
                    captures = cached.captures
                } else {
                    captures = search(
                        regexes[index],
                        in: subject,
                        from: position,
                        region: state.region
                    )
                    state.results[index] = CachedResult(
                        position: position,
                        captures: captures
                    )
                }

                guard let captures else {
                    continue
                }
                let start = captures[0].start
                if start < bestStart {
                    bestStart = start
                    bestMatch = ScannerMatch(
                        patternIndex: index,
                        captures: captures
                    )
                }
                if start == position {
                    break
                }
            }
            return bestMatch
        }
    }

    /// Searches with one compiled pattern and copies its capture groups.
    ///
    /// - Parameters:
    ///   - regex: The compiled pattern.
    ///   - subject: The line to search.
    ///   - position: The UTF-8 offset where the match may begin.
    ///   - region: The region Oniguruma fills with capture offsets.
    /// - Returns: The whole match and its groups, or `nil` when the pattern
    ///   does not match. A search that Oniguruma aborts, for example on its
    ///   backtracking limit, also counts as no match.
    private func search(
        _ regex: OnigRegex,
        in subject: ScannerSubject,
        from position: Int,
        region: UnsafeMutablePointer<OnigRegion>
    ) -> [CaptureRange]? {
        let status = subject.bytes.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return withUnsafePointer(to: UInt8(0)) { emptySubject in
                    c_oniguruma_search(regex, emptySubject, 0, 0, region)
                }
            }
            return c_oniguruma_search(
                regex,
                baseAddress,
                buffer.count,
                position,
                region
            )
        }
        guard status >= 0 else {
            return nil
        }

        let count = Int(region.pointee.num_regs)
        guard count > 0,
            let begins = region.pointee.beg,
            let ends = region.pointee.end
        else {
            return nil
        }
        var captures: [CaptureRange] = []
        captures.reserveCapacity(count)
        for group in 0..<count {
            captures.append(
                CaptureRange(start: Int(begins[group]), end: Int(ends[group]))
            )
        }
        return captures
    }
}
