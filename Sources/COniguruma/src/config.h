/// Describes the build platform to the vendored Oniguruma sources.
///
/// Upstream generates this header with its configure or CMake step. SwiftPM
/// cannot run either, so the values come from the compiler's predefined
/// macros, which keeps 32-bit targets such as watchOS arm64_32 correct.

#ifndef C_ONIGURUMA_CONFIG_H
#define C_ONIGURUMA_CONFIG_H

#define HAVE_ALLOCA 1
#define HAVE_ALLOCA_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_STDINT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1

#define SIZEOF_INT __SIZEOF_INT__
#define SIZEOF_LONG __SIZEOF_LONG__
#define SIZEOF_LONG_LONG __SIZEOF_LONG_LONG__
#define SIZEOF_VOIDP __SIZEOF_POINTER__

#endif
