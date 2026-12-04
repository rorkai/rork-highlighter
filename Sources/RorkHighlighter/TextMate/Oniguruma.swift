import COniguruma
import Foundation

/// Owns the process-wide setup that Oniguruma needs before it compiles
/// patterns.
enum Oniguruma {
    /// Records the result of initializing the UTF-8 tables exactly once.
    ///
    /// Swift initializes static constants lazily and atomically, which gives
    /// Oniguruma the single, ordered setup call it requires.
    private static let initializationStatus = c_oniguruma_initialize()

    /// Serializes pattern compilation.
    ///
    /// Oniguruma documents searches on distinct objects as independent but
    /// makes no such promise for compilation, which touches shared Unicode
    /// property tables. Compilation is rare, so one lock costs nothing
    /// measurable.
    private static let compilationLock = NSLock()

    /// Compiles one pattern with the syntax and options TextMate grammars use.
    ///
    /// - Parameter pattern: The pattern source as written in a grammar.
    /// - Returns: The compiled pattern, which the caller must free with
    ///   `onig_free`.
    /// - Throws: ``RegexCompilationError`` when Oniguruma rejects the pattern.
    static func compile(
        _ pattern: String
    ) throws(RegexCompilationError) -> OnigRegex {
        guard initializationStatus == ONIG_NORMAL else {
            throw RegexCompilationError(
                pattern: pattern,
                message: describe(errorCode: initializationStatus, info: nil)
            )
        }

        var bytes = Array(pattern.utf8)
        let length = bytes.count
        bytes.append(0)
        var regex: OnigRegex?
        compilationLock.lock()
        let failure = bytes.withUnsafeBufferPointer { buffer -> String? in
            var errorInfo = OnigErrorInfo()
            let status = c_oniguruma_compile(
                &regex,
                buffer.baseAddress,
                length,
                &errorInfo
            )
            guard status != ONIG_NORMAL else {
                return nil
            }
            // The error details point into the pattern bytes, so they are
            // formatted while the buffer is still valid.
            return describe(errorCode: status, info: errorInfo)
        }
        compilationLock.unlock()
        if let failure {
            throw RegexCompilationError(pattern: pattern, message: failure)
        }
        guard let regex else {
            throw RegexCompilationError(
                pattern: pattern,
                message: "Oniguruma reported success without a compiled pattern."
            )
        }
        return regex
    }

    /// Converts an Oniguruma error code into readable text.
    ///
    /// - Parameters:
    ///   - errorCode: The negative status returned by Oniguruma.
    ///   - info: The details Oniguruma recorded while compiling, if any.
    /// - Returns: Oniguruma's own description of the failure.
    static func describe(
        errorCode: Int32,
        info: OnigErrorInfo?
    ) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        var details = info ?? OnigErrorInfo()
        let length = buffer.withUnsafeMutableBufferPointer { output in
            c_oniguruma_describe_error(
                errorCode,
                &details,
                output.baseAddress,
                output.count
            )
        }
        return String(
            decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) },
            as: UTF8.self
        )
    }
}

/// Describes a pattern that Oniguruma could not compile.
struct RegexCompilationError: Error, Equatable, Sendable {
    /// Holds the rejected pattern source.
    let pattern: String

    /// Holds Oniguruma's explanation of the failure.
    let message: String
}
