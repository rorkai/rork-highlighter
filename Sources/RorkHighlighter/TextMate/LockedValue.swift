#if canImport(os)
    import os
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// Guards a mutable value with a lock so that shared engine objects stay
/// `Sendable`.
///
/// The package still supports operating systems that predate the standard
/// library's `Mutex`, so this wrapper uses `os_unfair_lock` on Apple platforms
/// and a POSIX mutex elsewhere.
final class LockedValue<Value>: @unchecked Sendable {
    /// Holds the guarded value, which is only touched while the lock is held.
    private var value: Value

    #if canImport(os)
        /// Points to the heap-allocated lock, which must never move.
        private let lock: UnsafeMutablePointer<os_unfair_lock>
    #else
        /// Points to the heap-allocated mutex, which must never move.
        private let lock: UnsafeMutablePointer<pthread_mutex_t>
    #endif

    /// Creates a lock around an initial value.
    ///
    /// - Parameter value: The value that later calls read and change.
    init(_ value: Value) {
        self.value = value
        #if canImport(os)
            lock = .allocate(capacity: 1)
            lock.initialize(to: os_unfair_lock())
        #else
            lock = .allocate(capacity: 1)
            lock.initialize(to: pthread_mutex_t())
            pthread_mutex_init(lock, nil)
        #endif
    }

    /// Releases the lock's storage.
    deinit {
        #if !canImport(os)
            pthread_mutex_destroy(lock)
        #endif
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    /// Runs a closure with exclusive access to the guarded value.
    ///
    /// - Parameter body: The work to perform while the lock is held. It must
    ///   not call back into the same lock.
    /// - Returns: The closure's result.
    /// - Throws: Whatever error the closure throws.
    func withLock<Result, Failure: Error>(
        _ body: (inout Value) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        #if canImport(os)
            os_unfair_lock_lock(lock)
            defer { os_unfair_lock_unlock(lock) }
        #else
            pthread_mutex_lock(lock)
            defer { pthread_mutex_unlock(lock) }
        #endif
        return try body(&value)
    }
}
