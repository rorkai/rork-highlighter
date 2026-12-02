/// Exposes Oniguruma to Swift together with the few calls that Swift cannot
/// make directly.
///
/// Oniguruma selects its encoding, syntax, and options through macros that
/// expand to the addresses of mutable globals, and it reports errors through
/// a variadic function. Swift imports neither, so these wrappers fix the
/// configuration that TextMate grammars expect in one place.

#ifndef C_ONIGURUMA_H
#define C_ONIGURUMA_H

#include <stddef.h>

#include "oniguruma.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Initializes Oniguruma's UTF-8 encoding tables.
///
/// Call it once per process before compiling the first pattern. Returns
/// `ONIG_NORMAL` on success.
int c_oniguruma_initialize(void);

/// Compiles a UTF-8 pattern with Oniguruma's default syntax and capture groups.
///
/// The syntax and options match the ones that TextMate engines use, so
/// grammar patterns keep their upstream meaning. Returns `ONIG_NORMAL` and
/// stores the compiled pattern in `regex`, or returns an error code and
/// fills `error_info`.
int c_oniguruma_compile(
    OnigRegex *regex,
    const OnigUChar *pattern,
    size_t pattern_length,
    OnigErrorInfo *error_info
);

/// Searches a UTF-8 subject for the leftmost match at or after `start`.
///
/// The whole subject stays visible to lookbehind assertions, and `\G`
/// matches at `start`. Returns the byte offset of the match, `ONIG_MISMATCH`,
/// or another negative error code.
int c_oniguruma_search(
    OnigRegex regex,
    const OnigUChar *subject,
    size_t subject_length,
    size_t start,
    OnigRegion *region
);

/// Writes a readable description of an Oniguruma error code.
///
/// The text is NUL-terminated and truncated to fit `capacity` bytes. The
/// function returns the number of bytes written before the terminator.
int c_oniguruma_describe_error(
    int code,
    const OnigErrorInfo *error_info,
    char *buffer,
    size_t capacity
);

#ifdef __cplusplus
}
#endif

#endif
