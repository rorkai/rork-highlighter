# Roadmap

The roadmap grows the language catalog and rendering layer without weakening
the initial API and correctness guarantees.

## Foundation

- Keep the Swift 6 package, one-shot API, incremental actor session, and common
  language fixtures green on macOS, iOS, and Linux.
- Preserve complete DocC coverage for maintained declarations.
- Maintain public-workflow benchmarks for catalog initialization, one-shot
  highlighting, incremental edits, embedded languages, theme resolution, and
  native rendering.

## Rendering

- Keep hierarchical theme resolution independent of any rendering framework.
- Keep the generic renderer contract independent of storage, layout, and
  drawing technology.
- Provide native `AttributedString` and `NSAttributedString` output on Apple
  platforms as optional conveniences.
- Keep incremental TextKit rendering aligned with session invalidation ranges
  as one concrete backend without rebuilding an entire attributed document.
- Keep raw highlight spans available for custom editors and servers.

## Common languages

- Track clean build time and grammar pack, object, linked executable, and
  resource sizes for the current 36 definitions.
- Keep the mobile and web set focused on formats with demonstrated demand.
- Highlight GraphQL inside JavaScript tagged templates again when a
  permissively licensed injection grammar can be pinned.

## Pack tooling

- Keep every grammar in one compressed resource so that adding a language adds
  no code.
- Keep the common pack's measured consumer footprint visible in public
  documentation.
- Revisit selectable packs only when measured consumer footprint or
  demonstrated consumer demand justifies the additional package and maintenance
  complexity. Use the release archive and consumer download and installation
  measurement conditions recorded in the
  [benchmark guide](../Benchmarks/README.md#ios-application-footprint).
