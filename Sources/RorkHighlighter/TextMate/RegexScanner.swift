import COniguruma

/// Holds the UTF-8 text of one line while scanners search it.
///
/// The tokenizer searches one line many times, so the subject is a reference
/// type that every search shares instead of copying the bytes. It also keeps
/// each scanner's cached results for this line, so that a search's answer
/// depends only on the searches of the same line, never on what other tasks
/// search through the same scanner in between.
final class ScannerSubject: Sendable {
    /// Holds the UTF-8 code units that patterns match against.
    let bytes: [UInt8]

    /// Holds the cached results of each scanner that searched this line.
    let cachedResults = LockedValue<[ObjectIdentifier: ScannerResults]>([:])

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

/// Remembers what one pattern returned for a subject.
struct CachedSearch: Sendable {
    /// Holds the position the search started from.
    let position: Int

    /// Holds the match, or `nil` when the pattern did not match.
    let captures: [CaptureRange]?
}

/// Holds one scanner's cached results for one subject.
struct ScannerResults: Sendable {
    /// Refers weakly to the scanner the results belong to, so that a new
    /// scanner that happens to reuse a released one's identifier never reads
    /// them.
    weak var scanner: RegexScanner?

    /// Holds each pattern's latest result, in the scanner's pattern order.
    var results: [CachedSearch?]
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
/// pattern wins a tie. The scanner searches the way vscode-oniguruma 2.0.1
/// does (2026-12-02). A line shorter than ``setSearchLimit`` bytes is
/// searched with an Oniguruma regular expression set, which tries every
/// pattern at each position and visits the line once. A longer line is
/// searched one pattern at a time, and a pattern's previous result stays
/// valid while it starts at or after the new position, so the scanner reuses
/// it instead of searching again. Patterns that use `\G` depend on the start
/// position and are always searched.
///
/// A scanner is safe to share across tasks. A lock serializes searches,
/// because Oniguruma's match regions are mutable. The cached results live in
/// each subject, so tasks that search different lines never disturb each
/// other's results.
final class RegexScanner: @unchecked Sendable {
    /// Holds the line length in bytes from which searching one pattern at a
    /// time with cached results beats the set.
    static let setSearchLimit = 1_000

    /// Holds the scanner's Oniguruma objects.
    private struct SearchState {
        /// Points to the set, which owns the compiled patterns and the
        /// region of each.
        let set: OpaquePointer

        /// Points to the region that searches of one pattern fill.
        let region: UnsafeMutablePointer<OnigRegion>
    }

    /// Holds the compiled patterns in priority order, which the set owns.
    private let regexes: [OnigRegex]

    /// Records which patterns contain `\G` and must never reuse a result.
    private let dependsOnStartPosition: [Bool]

    /// Guards the set and the region, which every search writes.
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

        var set: OpaquePointer?
        var members: [OnigRegex?] = regexes
        let status = members.withUnsafeMutableBufferPointer { buffer in
            onig_regset_new(&set, Int32(buffer.count), buffer.baseAddress)
        }
        guard status == ONIG_NORMAL, let set else {
            for regex in regexes {
                onig_free(regex)
            }
            throw RegexCompilationError(
                pattern: "",
                message: "Oniguruma could not combine \(patterns.count) patterns into a set. "
                    + Oniguruma.describe(errorCode: status, info: nil)
            )
        }
        guard let region = onig_region_new() else {
            onig_regset_free(set)
            throw RegexCompilationError(
                pattern: "",
                message: "Oniguruma could not allocate a match region."
            )
        }

        self.regexes = regexes
        self.dependsOnStartPosition = patterns.map { $0.contains("\\G") }
        self.state = LockedValue(
            SearchState(set: set, region: region)
        )
    }

    /// Frees the set with its compiled patterns, and the region.
    deinit {
        state.withLock { state in
            onig_regset_free(state.set)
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
    ///   tie, or `nil` when no pattern matches. A search that Oniguruma
    ///   aborts, for example on its backtracking limit, also counts as no
    ///   match.
    func findNextMatch(
        in subject: ScannerSubject,
        from position: Int
    ) -> ScannerMatch? {
        state.withLock { state in
            if subject.bytes.count < Self.setSearchLimit {
                return searchSet(state.set, in: subject, from: position)
            }

            return subject.cachedResults.withLock { caches in
                let key = ObjectIdentifier(self)
                var entry = caches[key]
                if entry?.scanner !== self {
                    entry = ScannerResults(
                        scanner: self,
                        results: Array(repeating: nil, count: regexes.count)
                    )
                }
                var cache = entry?.results ?? []
                let bestMatch = searchEachPattern(
                    in: subject,
                    from: position,
                    region: state.region,
                    cache: &cache
                )
                caches[key] = ScannerResults(scanner: self, results: cache)
                return bestMatch
            }
        }
    }

    /// Searches one pattern at a time, reusing each pattern's cached result
    /// while it stays valid for the new position.
    ///
    /// - Parameters:
    ///   - subject: The line to search.
    ///   - position: The UTF-8 offset where matches may begin.
    ///   - region: The region Oniguruma fills with capture offsets.
    ///   - cache: This scanner's cached results for the subject.
    /// - Returns: The leftmost match, preferring the earlier pattern on a
    ///   tie, or `nil` when no pattern matches.
    private func searchEachPattern(
        in subject: ScannerSubject,
        from position: Int,
        region: UnsafeMutablePointer<OnigRegion>,
        cache: inout [CachedSearch?]
    ) -> ScannerMatch? {
        var bestMatch: ScannerMatch?
        var bestStart = Int.max
        for index in regexes.indices {
            let captures: [CaptureRange]?
            if !dependsOnStartPosition[index],
                let cached = cache[index],
                cached.position <= position,
                (cached.captures.map { $0[0].start >= position } ?? true)
            {
                captures = cached.captures
            } else {
                captures = search(
                    regexes[index],
                    in: subject,
                    from: position,
                    region: region
                )
                cache[index] = CachedSearch(position: position, captures: captures)
            }

            guard let captures else {
                continue
            }
            let start = captures[0].start
            if start < bestStart {
                bestStart = start
                bestMatch = ScannerMatch(patternIndex: index, captures: captures)
            }
            if start == position {
                break
            }
        }
        return bestMatch
    }

    /// Searches every pattern of the set in one pass.
    ///
    /// - Parameters:
    ///   - set: The set of compiled patterns.
    ///   - subject: The line to search.
    ///   - position: The UTF-8 offset where the match may begin.
    /// - Returns: The leftmost match, or `nil` when no pattern matches.
    private func searchSet(
        _ set: OpaquePointer,
        in subject: ScannerSubject,
        from position: Int
    ) -> ScannerMatch? {
        var matchPosition: Int32 = 0
        let index = subject.bytes.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return withUnsafePointer(to: UInt8(0)) { emptySubject in
                    c_oniguruma_regset_search(set, emptySubject, 0, 0, &matchPosition)
                }
            }
            return c_oniguruma_regset_search(
                set,
                baseAddress,
                buffer.count,
                position,
                &matchPosition
            )
        }
        guard index >= 0, let region = onig_regset_get_region(set, index) else {
            return nil
        }
        return Self.captures(in: region).map {
            ScannerMatch(patternIndex: Int(index), captures: $0)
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
    ///   does not match.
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
        return Self.captures(in: region)
    }

    /// Copies the whole match and every group out of a region.
    ///
    /// - Parameter region: The region of a successful search.
    /// - Returns: The captures, or `nil` when the region holds none.
    private static func captures(
        in region: UnsafeMutablePointer<OnigRegion>
    ) -> [CaptureRange]? {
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
