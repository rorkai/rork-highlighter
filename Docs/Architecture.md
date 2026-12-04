# Architecture

Rork Highlighter separates grammar ownership from document highlighting. The
public API remains stable as the bundled catalog and its tooling grow.

## Public values

`LanguageID` and `LanguageCatalog` resolve canonical identifiers, aliases,
filenames, and file extensions without exposing grammar state.

`HighlightSnapshot`, `HighlightSpan`, `StyledHighlight`, and `UTF16Range` are
immutable `Sendable` values. A snapshot can resolve its spans through a theme
into ordered styled highlights without selecting a rendering framework.
Highlight ranges use UTF-16 because Foundation text systems use that
coordinate space, while the tokenizer itself matches UTF-8.

## Tokenizing

The engine under `Sources/RorkHighlighter/TextMate` is a Swift port of the
vscode-textmate tokenizer. It reads a document one line at a time. Each line
starts from the rule stack the previous line ended with, and its matches come
from Oniguruma, the regular expression library TextMate grammars are written
for. A line shorter than 1,000 bytes is searched with one Oniguruma regex set.
A longer line is searched one pattern at a time and reuses each pattern's last
match while it is still ahead, as vscode-oniguruma does.

`HighlightScopeMap` names each token. A token takes the name of its innermost
TextMate scope that a rule covers, and the longest dotted rule wins. The names
are the hierarchical highlight names the themes style, so a theme never
depends on how a grammar spells its scopes. Adjacent tokens with the same name
merge into one span, and spans from the highlighter never overlap.

## Document ownership

One-shot highlighting tokenizes a new document for each call.
`HighlightSession` owns one document inside an actor, which serializes edits.

A document keeps every line's spans and its end state. An edit tokenizes again
from the first changed line and stops at the first line after the edit whose
end state matches the state it had before. `HighlightUpdate` reports that span
of lines as its invalidation range and also exposes merged rendering ranges, so
any incremental backend can refresh only the affected portion of its
destination.

A line's spans depend only on its own text and the lines before it. Appending
text can therefore change only the last line, and
`HighlightSnapshot.stableUTF16Length` is the start of that line.

## Rendering boundaries

The tokenizer and theme layers do not depend on a presentation framework.
`HighlightRenderer` lets a backend select its own target and typed failure
without prescribing storage, layout, drawing, or font objects.

Native attributed-value functions form a separate Apple convenience layer.
`TextKitHighlightRenderer` is one optimized backend for existing UIKit and
AppKit storage. It does not define the general rendering model and does not own
an editor.

## Language definitions

`HighlightLanguage` holds discovery metadata and a grammar source. A bundled
language names its grammar in the pack, and a custom language holds a grammar
compiled from caller-supplied JSON. A bundled grammar compiles when its
language is first used, and each regular expression compiles the first time a
line needs it. Compiled grammars are cached and shared between threads.

Embedded languages come from the grammars themselves. A grammar includes
another by its scope name, as HTML includes JavaScript for `script` elements,
and a grammar that lists scopes under `injectTo` adds its patterns to them.

## Grammar pack

`TextMateGrammars.json` maps each bundled language to a grammar from a pinned
tm-grammars release. A language may load its own grammar and, transitively,
the grammars it embeds that belong to another bundled language or are listed
as supporting grammars. Injections from unrelated languages never apply.

`Tools/TextMate/build-pack.mjs` writes every grammar as a separate zlib stream
behind a JSON index into
`Sources/RorkHighlighter/Resources/TextMate/Grammars.pack`. A language inflates
only the grammars it can reach. `TextMateGrammars.lock.json` records the pack's
SHA-256 digest and the source and license of every grammar.

The library's code does not grow with the language count. All grammar data is
one compressed resource, which matters on platforms whose application code is
encrypted and therefore does not compress for download.

## Licensing

Rork-maintained Swift code uses Apache-2.0. Oniguruma, the bundled grammars,
and the vscode-textmate design the tokenizer ports retain their upstream
licenses, which `THIRD_PARTY_NOTICES.md` and `ThirdPartyLicenses/TextMate`
record.

The pack build rejects a grammar without a permissive license. Local validation
then verifies the checked-in pack against its lock.
