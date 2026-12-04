// swift-tools-version: 6.0

import PackageDescription

/// Defines the internal Clang target containing the vendored Oniguruma
/// regular expression library and its Swift-facing wrappers.
private let onigurumaTarget: Target = .target(
    name: "COniguruma",
    path: "Sources/COniguruma",
    exclude: [
        "COPYING",
        "src/unicode_egcb_data.c",
        "src/unicode_fold_data.c",
        "src/unicode_property_data.c",
        "src/unicode_property_data_posix.c",
        "src/unicode_wb_data.c",
    ],
    sources: ["src", "wrappers"],
    publicHeadersPath: "include",
    cSettings: [
        .headerSearchPath("src")
    ]
)

/// Defines the system zlib module that inflates the TextMate grammar pack.
private let zlibTarget: Target = .systemLibrary(
    name: "CZlib",
    path: "Sources/CZlib",
    providers: [
        .apt(["zlib1g-dev"])
    ]
)

/// Defines the public highlighting library and its package dependencies.
private let rorkHighlighterTarget: Target = .target(
    name: "RorkHighlighter",
    dependencies: [
        "COniguruma",
        "CZlib",
    ],
    resources: [
        .copy("Resources/TextMate")
    ]
)

/// Defines the validation target for the public highlighting library.
private let rorkHighlighterTestsTarget: Target = .testTarget(
    name: "RorkHighlighterTests",
    dependencies: [
        "RorkHighlighter"
    ],
    resources: [.copy("Fixtures")]
)

/// Defines the Swift library, its regular expression and compression
/// targets, and its validation tests.
let package = Package(
    name: "rork-highlighter",
    platforms: [
        .macOS(.v13),
        .macCatalyst(.v16),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "RorkHighlighter",
            targets: ["RorkHighlighter"]
        )
    ],
    targets: [
        onigurumaTarget,
        zlibTarget,
        rorkHighlighterTarget,
        rorkHighlighterTestsTarget,
    ],
    swiftLanguageModes: [.v6],
    cLanguageStandard: .c11
)
