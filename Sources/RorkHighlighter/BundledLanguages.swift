import Foundation

/// Adds identifiers for the languages bundled with the package.
extension LanguageID {
    /// Identifies the bundled Astro language.
    public static let astro: Self = "astro"

    /// Identifies the bundled Bash language.
    public static let bash: Self = "bash"

    /// Identifies the bundled C language.
    public static let c: Self = "c"

    /// Identifies the bundled C++ language.
    public static let cpp: Self = "cpp"

    /// Identifies the bundled CSS language.
    public static let css: Self = "css"

    /// Identifies the bundled Dockerfile language.
    public static let dockerfile: Self = "dockerfile"

    /// Identifies the bundled dotenv language.
    public static let dotenv: Self = "dotenv"

    /// Identifies the bundled Go language.
    public static let go: Self = "go"

    /// Identifies the bundled GraphQL language.
    public static let graphql: Self = "graphql"

    /// Identifies the bundled Groovy language.
    public static let groovy: Self = "groovy"

    /// Identifies the bundled HTML language.
    public static let html: Self = "html"

    /// Identifies the bundled Java language.
    public static let java: Self = "java"

    /// Identifies the bundled JavaScript language.
    public static let javascript: Self = "javascript"

    /// Identifies the bundled JSDoc language.
    public static let jsdoc: Self = "jsdoc"

    /// Identifies the bundled JSON language.
    public static let json: Self = "json"

    /// Identifies the bundled JSON5 language.
    public static let json5: Self = "json5"

    /// Identifies the bundled Kotlin language.
    public static let kotlin: Self = "kotlin"

    /// Identifies the bundled Markdown language.
    public static let markdown: Self = "markdown"

    /// Identifies the bundled Markdown Inline language.
    public static let markdownInline: Self = "markdown-inline"

    /// Identifies the bundled MDX language.
    public static let mdx: Self = "mdx"

    /// Identifies the bundled Objective-C language.
    public static let objectiveC: Self = "objective-c"

    /// Identifies the bundled Java Properties language.
    public static let properties: Self = "properties"

    /// Identifies the bundled Python language.
    public static let python: Self = "python"

    /// Identifies the bundled Regular Expression language.
    public static let regex: Self = "regex"

    /// Identifies the bundled Ruby language.
    public static let ruby: Self = "ruby"

    /// Identifies the bundled Rust language.
    public static let rust: Self = "rust"

    /// Identifies the bundled SCSS language.
    public static let scss: Self = "scss"

    /// Identifies the bundled SQL language.
    public static let sql: Self = "sql"

    /// Identifies the bundled Svelte language.
    public static let svelte: Self = "svelte"

    /// Identifies the bundled Swift language.
    public static let swift: Self = "swift"

    /// Identifies the bundled TOML language.
    public static let toml: Self = "toml"

    /// Identifies the bundled TSX language.
    public static let tsx: Self = "tsx"

    /// Identifies the bundled TypeScript language.
    public static let typescript: Self = "typescript"

    /// Identifies the bundled Vue language.
    public static let vue: Self = "vue"

    /// Identifies the bundled XML language.
    public static let xml: Self = "xml"

    /// Identifies the bundled YAML language.
    public static let yaml: Self = "yaml"
}

/// Builds the catalog of languages bundled with the package.
extension LanguageCatalog {
    /// Names the bundled grammar pack in resource errors.
    static let bundledPackResource = "TextMate/Grammars.pack"

    /// Creates the catalog bundled with the package.
    ///
    /// The catalog reads the bundled grammar pack once per process. Each
    /// language compiles its grammar the first time a document needs it.
    ///
    /// - Returns: A catalog containing every bundled language definition.
    /// - Throws: ``HighlighterError`` when the grammar pack is missing or
    ///   unreadable.
    public static func standard() throws(HighlighterError) -> Self {
        try standardCatalogResult.get()
    }

    /// Caches the bundled catalog for the process.
    private static let standardCatalogResult: Result<LanguageCatalog, HighlighterError> = {
        guard TextMateGrammarPack.bundledURL != nil else {
            return .failure(.missingResource(bundledPackResource))
        }
        let pack: TextMateGrammarPack
        switch TextMateGrammarPack.bundled {
        case .success(let bundled):
            pack = bundled
        case .failure(let error):
            return .failure(
                .unreadableResource(resource: bundledPackResource, message: error.message)
            )
        }
        do throws(HighlighterError) {
            return .success(
                try LanguageCatalog(
                    languages: pack.languageDescriptions.map { HighlightLanguage($0, in: pack) }
                )
            )
        } catch {
            return .failure(error)
        }
    }()
}
