# Changelog

This document records the user-visible changes in each Rork Highlighter
release.

## 0.5.0 - Unreleased

### Changed

- Highlighting now uses TextMate grammars from tm-grammars 1.32.22 on a
  vendored Oniguruma 6.9.10 instead of Tree-sitter parsers. The 36 bundled
  languages keep their identifiers, aliases, and file mappings, and their 42
  grammars ship as one compressed 331,617-byte resource. The library's code no
  longer grows with each language.
- Highlight names come from TextMate scopes through a fixed map to the names
  the themes already style, so existing themes keep working. Some tokens change
  color. Calls, JSX tags, and Kotlin packages gain colors, while Swift property
  declarations and custom type names that the grammar leaves unscoped render in
  the base color.
- Spans produced by the highlighter no longer overlap.
- `HighlightSnapshot.stableUTF16Length` is now the start of the last line,
  because appending text can change only that line. When the line before it
  ends in a lone carriage return, the boundary moves to that line's start,
  since an appended line feed joins the two.
- Lines end at a line feed, a carriage return, both together, U+0085, U+2028,
  or U+2029, as they do in TextKit.
- Edits and highlight ranges need only Unicode scalar boundaries, not
  character boundaries. `attributedString(theme:font:)` widens a range that
  ends inside a character, such as a letter without its combining accent, to
  the whole character instead of throwing.
- A custom language whose embedded grammar shares a scope name with another
  of its grammars now throws `HighlighterError.invalidGrammar`.
- `HighlightSession` tokenizes again from the first edited line until a line
  ends in its previous state, and `HighlightUpdate.invalidatedRanges` reports
  those lines.
- Linux builds need the zlib development headers.

### Added

- Added `HighlightLanguage.init(id:displayName:aliases:fileExtensions:filenames:grammar:embeddedGrammars:)`,
  which registers a custom language from a TextMate grammar in JSON together
  with the grammars it embeds.
- Added `HighlighterError.invalidGrammar(language:message:)` for a grammar or
  pattern that cannot be read or compiled.

### Removed

- Removed the Tree-sitter `HighlightLanguage` initializer that took a parser
  pointer and query sources, and `LanguageQueryKind`.
- Removed `HighlighterConfiguration`, `Highlighter.configuration`, and the
  `configuration` parameters of `Highlighter.init(configuration:)` and
  `Highlighter.init(catalog:configuration:)`. Use `Highlighter()` and
  `Highlighter(catalog:)`.
- Removed the `HighlighterError` cases `missingHighlightsQuery`,
  `invalidQuery`, `incompatibleLanguageABI`, `bundledCatalogInitializationFailed`,
  `missingParser`, `parsingFailed`, `highlightingFailed`, and
  `documentTooLarge`.
- Removed the swift-tree-sitter dependency, the bundled parser target, and the
  query resources.
- GraphQL inside JavaScript tagged templates is no longer highlighted, because
  the bundled grammars have no such injection.

### Fixed

- On macOS, the default rendering font no longer comes back nil and raises an
  exception when another thread releases the last monospaced system font at
  the same moment. AppKit's `monospacedSystemFont(ofSize:weight:)` returns nil
  in that race on macOS 27.0.1, so the default now comes from Core Text.

## 0.4.0 - 2026-08-24

### Added

- Added `HighlightSnapshot.stableUTF16Length`, which reports how much of the
  leading source parses without end-of-input recovery. Streaming clients can
  render exact captures before the boundary and keep the speculative tail
  neutral until it settles.

### Fixed

- Session captures now always match a one-shot highlight of the same text.
  The bounded incremental query missed patterns that match or stop matching
  nodes whose own structure never changed, which let stale classifications
  survive appends.
- Session invalidation ranges now cover every capture difference between two
  revisions, so incremental renderers no longer leave stale styles outside
  Tree-sitter's structural change ranges.

## 0.3.0 - 2026-08-07

### Added

- Added a framework-agnostic renderer contract for complete snapshots and
  incremental updates with typed backend targets and failures.
- Added named `StyledHighlight` values and snapshot-level theme resolution for
  custom rendering backends.
- Added reusable TextKit rendering that applies incremental invalidation ranges
  to existing `NSTextStorage` while preserving paragraph and custom attributes.
- Added a typed `TextKitRenderingError` contract for invalid snapshots and
  mismatched storage.
- Added separate guides for low-level rendering, native attributed output, and
  editable TextKit integration.

## 0.2.1 - 2026-08-03

### Added

- Added public-workflow performance benchmarks for parsing, incremental edits,
  injections, theme resolution, and native attributed rendering.
- Added opt-in same-corpus comparisons with HighlightKit, swift-highlight, and
  highlight.js.
- Added clean-build and distribution-size measurement for generated parser
  sources, compiled objects, linked code, and query resources.

### Changed

- Incremental sessions now retain unaffected captures and query only
  Tree-sitter's invalidated syntax region while preserving complete snapshots.
- One-shot highlighting now skips nested-language traversal when bundled
  metadata proves no injection can match. It consumes lightweight
  predicate-aware captures with cached names and avoids unnecessary
  whole-result sorting.
- Native attributed rendering now reuses resolved styles, colors, and font
  faces and recognizes parser-produced ranges.

## 0.2.0 - 2026-07-31

### Added

- Added renderer-neutral light and dark themes with hierarchical Tree-sitter
  capture matching.
- Added native SwiftUI `AttributedString` and TextKit `NSAttributedString`
  rendering with caller-selected fonts, typed range errors, and Unicode-safe
  UTF-16 conversion.

### Changed

- Built-in themes now leave attributed text backgrounds unset so the
  surrounding editor or view controls its canvas.
- The Rork Dark numeric-literal color now uses a quieter gold that sits
  naturally beside the surrounding syntax.

## 0.1.0 - 2026-07-31

### Added

- Added one-shot syntax highlighting backed by Tree-sitter.
- Added actor-isolated incremental highlighting sessions with UTF-16 edits and
  invalidation ranges.
- Added a bundled catalog of 36 languages for mobile and web development,
  including nested-language injections.
- Added typed `HighlighterError` contracts for highlighting operations.
- Added deterministic language discovery through identifiers, aliases,
  filenames, and file extensions.
- Added reproducible parser vendoring with pinned revisions, locked file
  hashes, audited licenses, and retained third-party notices.
- Added Swift 6 concurrency checking, complete maintained-code documentation,
  cross-platform tests, and iOS build validation.
