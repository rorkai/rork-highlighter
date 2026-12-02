# Contributing

Thank you for improving Rork Highlighter.

## Design expectations

Follow the Swift API Design Guidelines and preserve source compatibility unless
a release plan explicitly allows a breaking change. Prefer concrete value types
at public boundaries and keep mutable parser state inside an actor.

Every maintained Swift declaration requires a DocC comment, including private
and internal declarations. The comment should explain purpose, ownership, units,
or a non-obvious constraint. It should not restate the declaration.

Every declaration in an authored C header requires consecutive `///` lines.
Generated parser sources, their support headers, and the vendored Oniguruma
sources remain byte-for-byte upstream files and are exempt from project
documentation rules.

Documentation uses complete prose. Avoid label-and-fragment colon patterns,
semicolon-joined clauses, and em dashes.

## Language changes

A parser and its queries must use compatible pinned upstream revisions. Before
adding a grammar, verify its parser ABI, compile every query, run a
representative highlight fixture, and audit the license of every distributed
file.

Official packs accept only permissive licenses suitable for Apache-2.0
distribution. Update `THIRD_PARTY_NOTICES.md` whenever bundled third-party
content changes.

Edit `LanguagePack.json` when changing the common pack, then regenerate all
managed files:

```bash
make vendor-languages
```

The generated lock stores a SHA-256 digest for every parser, support header,
query, license, and generated interface. `make check` verifies those bytes
without accessing the network.

## Regular expression engine

`Sources/COniguruma` vendors a pinned Oniguruma release for TextMate grammar
patterns. Update it only through the vendoring script, which downloads the
release archive, checks its published SHA-256 digest, and records every copied
file in `Oniguruma.lock.json`:

```bash
make vendor-oniguruma
```

`make check` verifies those bytes without accessing the network.

## TextMate tokenizer

`Sources/RorkHighlighter/TextMate` ports the tokenizer of vscode-textmate, the
engine that editors and Shiki use for TextMate grammars. The tests compare its
tokens with references that vscode-textmate 9.4.0 and vscode-oniguruma 2.0.1
produce for the grammars and samples in
`Tests/RorkHighlighterTests/Fixtures/TextMate` and for a sample of every
language in `Tests/RorkHighlighterTests/Fixtures/TextMatePack`. After changing a sample, a
fixture grammar, or the manifest, regenerate the references with Node.js 20 or
later:

```bash
make textmate-references
```

A difference from a reference is a tokenizer bug unless the reference engine
is shown to be wrong, so do not edit reference files by hand.

## TextMate grammars

`TextMateGrammars.json` maps each language to a grammar from a pinned
tm-grammars release. A language also loads the grammars it embeds when they
belong to another bundled language or appear under `supportingGrammars`.
Grammars must carry a permissive license. A grammar that tm-grammars records
without one needs an entry under `licenseOverrides` that quotes the upstream
license. Rebuild the pack, its lock, the retained licenses, and the TextMate
section of `THIRD_PARTY_NOTICES.md` after changing the manifest or the pinned
version, then regenerate the references:

```bash
make vendor-textmate-grammars
make textmate-references
```

`make check` verifies the pack against its lock without accessing the network.

## Highlight names

`HighlightScopeMap` turns TextMate scopes into the highlight names that themes
style, such as `keyword` or `string.escape`. A token takes the name of its
innermost scope that a rule covers, and the longest matching rule wins. When a
grammar's tokens get the wrong color, change the rule rather than the themes,
and compare the result in the light and dark themes.

## Validation

Run the full validation before opening a pull request:

```bash
make check
```

Use the formatter when lint reports style differences:

```bash
make format
```

Generated parser tables are reviewed through their pinned upstream revision and
generation metadata. Do not hand-edit them.

## Release preparation

Compare the public API with the previous release before preparing a new minor
or patch version:

```bash
swift package diagnose-api-breaking-changes <previous-tag> \
  --products RorkHighlighter
```

Resolve every reported break or choose a major release before continuing.
Promote the completed changelog entry and update the public package version,
SwiftPM installation example, and DocC archive metadata together.

Run `make check` and the release benchmarks after those edits. Once the release
PR merges, tag its merge commit and publish the GitHub release from the matching
changelog entry.
