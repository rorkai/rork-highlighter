# Registering Languages

Connect a TextMate grammar to Rork Highlighter.

The standard catalog already includes the common language pack. Use direct
registration for a private grammar or a language outside that pack.

## Create a definition

A definition combines discovery metadata with a TextMate grammar in JSON, the
format of `.tmLanguage.json` files:

```swift
let grammar = Data(#"""
    {
      "scopeName": "source.ini-lite",
      "patterns": [
        { "match": "^\\s*[;#].*$", "name": "comment.line.ini-lite" },
        { "match": "^\\s*\\[[^\\]]*\\]", "name": "entity.name.section.ini-lite" }
      ]
    }
    """#.utf8)

let iniLite = try HighlightLanguage(
    id: "ini-lite",
    displayName: "INI Lite",
    aliases: ["inilite"],
    fileExtensions: ["inil"],
    grammar: grammar
)
```

Pass the grammars that the language's grammar includes by scope name as
`embeddedGrammars`. An embedded grammar that lists scopes under `injectTo`
injects its patterns into them.

The initializer reads every grammar and compiles its rules immediately, so a
malformed grammar fails with ``HighlighterError/invalidGrammar(language:message:)``
before source text is opened. Regular expressions compile the first time a
line needs them, and a pattern Oniguruma rejects fails highlighting with the
same error.

Tokens take the highlight names of their TextMate scopes through the same map
the bundled languages use. Scopes that follow common TextMate conventions, such
as `comment`, `string`, `keyword`, and `entity.name.function`, get the matching
theme colors.

## Build a catalog

Create a deterministic catalog from one or more definitions:

```swift
let catalog = try LanguageCatalog(languages: [iniLite])
let highlighter = Highlighter(catalog: catalog)
```

Catalog construction rejects duplicate identifiers, aliases, file extensions,
and exact filenames.

The official common pack ships its grammars behind one SwiftPM product and
constructs its catalog automatically.
