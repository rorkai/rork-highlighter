/// Implements the Swift-facing calls declared in COniguruma.h.
///
/// The functions only translate between plain C values and Oniguruma's
/// macro-based configuration, so they hold no state of their own.

#include <string.h>

#include "COniguruma.h"

int c_oniguruma_initialize(void) {
    OnigEncoding encodings[1] = {ONIG_ENCODING_UTF8};
    return onig_initialize(encodings, 1);
}

int c_oniguruma_compile(
    OnigRegex *regex,
    const OnigUChar *pattern,
    size_t pattern_length,
    OnigErrorInfo *error_info
) {
    return onig_new(
        regex,
        pattern,
        pattern + pattern_length,
        ONIG_OPTION_CAPTURE_GROUP,
        ONIG_ENCODING_UTF8,
        ONIG_SYNTAX_DEFAULT,
        error_info
    );
}

int c_oniguruma_search(
    OnigRegex regex,
    const OnigUChar *subject,
    size_t subject_length,
    size_t start,
    OnigRegion *region
) {
    if (start > subject_length) {
        return ONIG_MISMATCH;
    }
    const OnigUChar *end = subject + subject_length;
    return onig_search(
        regex,
        subject,
        end,
        subject + start,
        end,
        region,
        ONIG_OPTION_NONE
    );
}

int c_oniguruma_regset_search(
    OnigRegSet *set,
    const OnigUChar *subject,
    size_t subject_length,
    size_t start,
    int *match_position
) {
    if (start > subject_length) {
        return ONIG_MISMATCH;
    }
    const OnigUChar *end = subject + subject_length;
    return onig_regset_search(
        set,
        subject,
        end,
        subject + start,
        end,
        ONIG_REGSET_POSITION_LEAD,
        ONIG_OPTION_NONE,
        match_position
    );
}

int c_oniguruma_describe_error(
    int code,
    const OnigErrorInfo *error_info,
    char *buffer,
    size_t capacity
) {
    if (capacity == 0) {
        return 0;
    }
    OnigUChar message[ONIG_MAX_ERROR_MESSAGE_LEN];
    int length = onig_error_code_to_str(
        message,
        code,
        (OnigErrorInfo *)error_info
    );
    if (length < 0) {
        length = 0;
    }
    size_t copied = (size_t)length < capacity - 1 ? (size_t)length : capacity - 1;
    memcpy(buffer, message, copied);
    buffer[copied] = '\0';
    return (int)copied;
}
