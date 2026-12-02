import Foundation
import Testing

@testable import RorkHighlighter

/// Verifies every grammar distributed in the bundled language pack.
@Suite
struct BundledLanguageTests {
    /// Confirms the fixture corpus covers every bundled language exactly once.
    ///
    /// - Throws: ``HighlighterError`` when the catalog cannot be initialized.
    @Test
    func providesFixtureForEveryBundledLanguage() throws {
        let catalog = try LanguageCatalog.standard()
        let fixtureLanguages = bundledLanguageFixtures.map(\.language)
        let catalogLanguages = catalog.languages.map(\.id)

        #expect(Set(fixtureLanguages).count == fixtureLanguages.count)
        #expect(Set(fixtureLanguages) == Set(catalogLanguages))
    }

    /// Confirms each bundled grammar produces a representative highlight name.
    ///
    /// - Parameter fixture: The language, source text, and expected name.
    /// - Throws: ``HighlighterError`` when the fixture cannot be highlighted.
    @Test(arguments: bundledLanguageFixtures)
    private func highlightsBundledLanguage(
        _ fixture: BundledLanguageFixture
    ) throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight(
            fixture.source,
            as: fixture.language
        )

        #expect(snapshot.language == fixture.language)
        #expect(snapshot.highlights.contains { $0.scope == fixture.expectedScope })
    }

    /// Confirms a session that receives each fixture one line at a time ends
    /// with the one-shot highlights.
    ///
    /// Every grammar carries its own line states, so this checks that the
    /// session stops tokenizing only where every grammar's state settles.
    ///
    /// - Parameter fixture: The language and source text to stream.
    /// - Throws: ``HighlighterError`` when either path cannot highlight the
    ///   fixture.
    @Test(arguments: bundledLanguageFixtures)
    private func matchesOneShotHighlightingWhenStreamed(
        _ fixture: BundledLanguageFixture
    ) async throws {
        let highlighter = try Highlighter()
        let session = try highlighter.makeSession("", as: fixture.language)
        var length = 0
        for line in fixture.source.split(separator: "\n", omittingEmptySubsequences: false) {
            let chunk = length == 0 ? String(line) : "\n" + line
            try await session.replaceCharacters(
                in: UTF16Range(location: length, length: 0),
                with: chunk
            )
            length += chunk.utf16.count
        }

        let streamed = try await session.snapshot()
        let oneShot = try highlighter.highlight(fixture.source, as: fixture.language)

        #expect(streamed.text == fixture.source)
        #expect(streamed.highlights == oneShot.highlights)
    }

    /// Confirms HTML script elements are highlighted with the JavaScript
    /// grammar.
    @Test
    func highlightsJavaScriptInjectedIntoHTML() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight(
            "<script>const enabled = true;</script>",
            as: .html
        )

        #expect(snapshot.highlights.contains { $0.scope == "keyword" })
        #expect(snapshot.highlights.contains { $0.scope == "boolean" })
    }

    /// Confirms fenced Markdown code is highlighted with the fence's
    /// language.
    @Test
    func highlightsSwiftInjectedIntoMarkdown() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight(
            """
            # Example

            ```swift
            let enabled = true
            ```
            """,
            as: .markdown
        )

        #expect(snapshot.highlights.contains { $0.scope == "keyword" })
        #expect(snapshot.highlights.contains { $0.scope == "boolean" })
    }

    /// Confirms JavaScript documentation comments and regular expressions
    /// get their own highlights.
    @Test
    func highlightsSupportLanguagesInjectedIntoJavaScript() throws {
        let highlighter = try Highlighter()
        let source = """
            /** @param {string} value */
            const matcher = /(foo|bar)+/;
            """
        let quantifierRange = (source as NSString).range(of: "+")
        let snapshot = try highlighter.highlight(source, as: .javascript)

        #expect(snapshot.highlights.contains { $0.scope == "type" })
        #expect(
            snapshot.highlights.contains {
                $0.scope == "operator"
                    && $0.range
                        == UTF16Range(
                            location: quantifierRange.location,
                            length: quantifierRange.length
                        )
            }
        )
    }

    /// Confirms Vue script blocks select TypeScript through their language
    /// attribute.
    @Test
    func highlightsTypeScriptInjectedIntoVue() throws {
        let highlighter = try Highlighter()
        let snapshot = try highlighter.highlight(
            #"<script lang="ts">const value: boolean = true;</script>"#,
            as: .vue
        )

        #expect(snapshot.highlights.contains { $0.scope == "type.builtin" })
    }
}

/// Holds one representative bundled-language highlighting expectation.
private struct BundledLanguageFixture: CustomTestStringConvertible, Sendable {
    /// Identifies the language of the fixture.
    let language: LanguageID

    /// Holds the complete source text of the fixture.
    let source: String

    /// Holds a highlight name that the language's grammar must produce.
    let expectedScope: String

    /// Describes the fixture by language in parameterized test output.
    var testDescription: String {
        language.rawValue
    }
}

/// Provides one representative source sample for every bundled language.
private let bundledLanguageFixtures: [BundledLanguageFixture] = [
    BundledLanguageFixture(
        language: .astro,
        source: """
            ---
            const title = "Hello";
            ---
            <main class="app">
              <h1>{title}</h1>
            </main>
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .bash,
        source: """
            #!/usr/bin/env bash
            set -euo pipefail
            name="${1:-Rork}"
            if [[ -n "$name" ]]; then
              echo "Hello, $name"
            fi
            """ + "\n",
        expectedScope: "string"
    ),
    BundledLanguageFixture(
        language: .c,
        source: """
            #include <stdbool.h>

            typedef struct {
                int value;
            } Widget;

            static bool is_ready(const Widget *widget) {
                return widget != 0 && widget->value > 0;
            }
            """ + "\n",
        expectedScope: "number"
    ),
    BundledLanguageFixture(
        language: .cpp,
        source: """
            #include <string>

            class Widget {
            public:
                explicit Widget(std::string name) : name_(name) {}
                const std::string& name() const { return name_; }

            private:
                std::string name_;
            };
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .css,
        source: """
            :root {
              --accent: #7c3aed;
            }

            body .card:hover {
              color: var(--accent);
              display: grid;
            }

            @media (min-width: 768px) {
              .card { grid-template-columns: 1fr 1fr; }
            }
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .dockerfile,
        source: """
            FROM node:22-alpine AS build
            WORKDIR /app
            COPY package*.json ./
            RUN npm ci
            COPY . .
            CMD ["npm", "start"]
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .dotenv,
        source: """
            EXPO_PUBLIC_API_URL=https://api.example.com
            ENABLED=true
            EMPTY=
            """ + "\n",
        expectedScope: "variable"
    ),
    BundledLanguageFixture(
        language: .go,
        source: """
            package main

            import "fmt"

            type App struct {
                Name string
            }

            func (app App) Greet() string {
                return fmt.Sprintf("Hello, %s", app.Name)
            }

            var version = 1
            """ + "\n",
        expectedScope: "number"
    ),
    BundledLanguageFixture(
        language: .graphql,
        source: """
            query Viewer($id: ID!) {
              user(id: $id) {
                ...UserFields
              }
            }

            fragment UserFields on User {
              id
              name
            }
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .groovy,
        source: """
            class Greeter {
                String greet(String name) {
                    def enabled = true
                    return "Hello, ${name}"
                }
            }
            """ + "\n",
        expectedScope: "constant.builtin"
    ),
    BundledLanguageFixture(
        language: .html,
        source: """
            <!doctype html>
            <html lang="en">
              <head><title>Rork</title></head>
              <body>
                <main data-ready="true">Hello</main>
              </body>
            </html>
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .java,
        source: """
            package com.example;

            public final class Greeter {
                private final String name;

                public Greeter(String name) {
                    this.name = name;
                }

                public String greeting() {
                    return "Hello, " + name;
                }
            }
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .javascript,
        source: """
            export async function fetchUser(id) {
              const response = await fetch(`/users/${id}`);
              return response.json();
            }
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .jsdoc,
        source: """
            /**
             * Greets a user.
             * @param {string} name The display name.
             * @returns {Promise<string>} A greeting.
             */
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .json,
        source: """
            {
              "name": "Rork",
              "enabled": true,
              "targets": ["ios", "web"],
              "settings": {
                "retries": 3
              }
            }
            """ + "\n",
        expectedScope: "string.special.key"
    ),
    BundledLanguageFixture(
        language: .json5,
        source: """
            {
              // Expo accepts JSON5-style configuration.
              name: 'Rork',
              enabled: true,
              targets: ['ios', 'web'],
            }
            """ + "\n",
        expectedScope: "constant.builtin"
    ),
    BundledLanguageFixture(
        language: .kotlin,
        source: """
            package com.example

            data class User(val name: String)

            fun User.greeting(): String = "Hello, $name"

            val enabled = true
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .markdown,
        source: """
            # Rork

            Modern mobile development includes:

            - Swift
            - Kotlin
            - TypeScript

            Read the [documentation](https://example.com).

            ```swift
            let enabled = true
            ```
            """ + "\n",
        expectedScope: "markup.heading"
    ),
    BundledLanguageFixture(
        language: .markdownInline,
        source: "**bold**, *emphasized*, [linked](https://example.com), and `code`.",
        expectedScope: "markup.strong"
    ),
    BundledLanguageFixture(
        language: .mdx,
        source: """
            export const title = "Rork"

            # Rork

            <Card enabled>
              Welcome, **developer**.
            </Card>
            """ + "\n",
        expectedScope: "markup.heading"
    ),
    BundledLanguageFixture(
        language: .objectiveC,
        source: """
            #import <Foundation/Foundation.h>

            @interface Greeter : NSObject
            @property(nonatomic, copy) NSString *name;
            - (instancetype)initWithName:(NSString *)name;
            @end

            @implementation Greeter
            - (instancetype)initWithName:(NSString *)name {
                self = [super init];
                if (self) {
                    _name = [name copy];
                }
                return self;
            }
            @end
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .properties,
        source: """
            # Application settings
            app.name=Rork
            enabled=true
            greeting=Hello\\ World
            """ + "\n",
        expectedScope: "property"
    ),
    BundledLanguageFixture(
        language: .python,
        source: """
            from dataclasses import dataclass

            @dataclass
            class User:
                name: str

                def greeting(self) -> str:
                    return f"Hello, {self.name}"
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .regex,
        source: #"^(http|https):\/\/([a-z0-9.-]+)(\/.*)?$"#,
        expectedScope: "punctuation.bracket"
    ),
    BundledLanguageFixture(
        language: .ruby,
        source: """
            class User
              attr_reader :name

              def initialize(name:)
                @name = name
              end

              def greeting
                "Hello, #{@name}"
              end
            end
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .rust,
        source: """
            #[derive(Debug)]
            struct User {
                name: String,
            }

            impl User {
                fn greeting(&self) -> String {
                    format!("Hello, {}", self.name)
                }
            }
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .scss,
        source: """
            $accent: #7c3aed;

            @mixin card($padding: 1rem) {
              padding: $padding;
            }

            .card {
              @include card(1rem);

              &:hover {
                color: $accent;
              }
            }
            """ + "\n",
        expectedScope: "variable"
    ),
    BundledLanguageFixture(
        language: .sql,
        source: """
            CREATE TABLE users (
              id INTEGER PRIMARY KEY,
              name TEXT NOT NULL,
              enabled BOOLEAN DEFAULT TRUE
            );

            SELECT id, name
            FROM users
            WHERE enabled = TRUE
            ORDER BY name;
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .svelte,
        source: """
            <script lang="ts">
              export let name: string;
              let count = 0;
            </script>

            <button on:click={() => count += 1}>{name}: {count}</button>

            <style>
              button { color: rebeccapurple; }
            </style>
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .swift,
        source: """
            import Foundation

            struct User: Sendable {
                let name: String

                func greeting() -> String {
                    "Hello, \\(name)"
                }
            }

            let users = [User(name: "Rork")]
            """ + "\n",
        expectedScope: "keyword"
    ),
    BundledLanguageFixture(
        language: .toml,
        source: """
            [app]
            name = "Rork"
            enabled = true
            targets = ["ios", "web"]

            [app.theme]
            accent = "#7c3aed"
            """ + "\n",
        expectedScope: "boolean"
    ),
    BundledLanguageFixture(
        language: .tsx,
        source: """
            interface GreetingProps {
              name: string;
              enabled?: boolean;
            }

            export function Greeting({ name, enabled = true }: GreetingProps) {
              return <h1 data-enabled={enabled}>Hello, {name}</h1>;
            }
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .typescript,
        source: """
            interface User {
              id: string;
              enabled: boolean;
            }

            export async function loadUser(id: string): Promise<User> {
              const response = await fetch(`/users/${id}`);
              return response.json() as Promise<User>;
            }
            """ + "\n",
        expectedScope: "type.builtin"
    ),
    BundledLanguageFixture(
        language: .vue,
        source: """
            <script setup lang="ts">
            const props = defineProps<{ name: string }>()
            </script>

            <template>
              <h1 v-if="props.name">Hello, {{ props.name }}</h1>
            </template>

            <style scoped>
            h1 { color: rebeccapurple; }
            </style>
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .xml,
        source: """
            <?xml version="1.0" encoding="UTF-8"?>
            <manifest xmlns="https://example.com/schema">
              <application enabled="true">
                <name>Rork</name>
              </application>
            </manifest>
            """ + "\n",
        expectedScope: "tag"
    ),
    BundledLanguageFixture(
        language: .yaml,
        source: """
            name: Rork
            targets:
              - ios
              - web
            defaults: &defaults
              enabled: true
            production:
              <<: *defaults
              api_url: https://api.example.com
            """ + "\n",
        expectedScope: "boolean"
    ),
]
