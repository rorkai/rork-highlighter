import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import oniguruma from "vscode-oniguruma";
import textmate from "vscode-textmate";
import {
  grammarPackageDirectory,
  loadPackModel,
  noticeSections,
  repositoryRoot,
  toolDirectory,
} from "./pack-model.mjs";

/**
 * The test fixtures live beside the Swift tests that read them.
 */
const fixtureRoot = join(repositoryRoot, "Tests", "RorkHighlighterTests", "Fixtures");

/**
 * The fixtures that exercise the tokenizer with chosen grammars.
 */
const tokenizerFixtureDirectory = join(fixtureRoot, "TextMate");

/**
 * The fixtures that exercise every language in the grammar pack.
 */
const packFixtureDirectory = join(fixtureRoot, "TextMatePack");

/**
 * Describes a grammar the reference registry can load.
 *
 * @typedef {object} RegistryGrammar
 * @property {string} path This names the grammar in error messages.
 * @property {string} content This is the grammar's JSON text.
 * @property {string[]} injectTo These are the scopes the grammar injects itself into.
 */

/**
 * Copies the named tm-grammars files unchanged and writes their notices.
 *
 * @param {string[]} names The grammar names, such as `json`.
 */
function copyPackageGrammars(names) {
  const grammarDirectory = join(tokenizerFixtureDirectory, "Grammars");
  mkdirSync(grammarDirectory, { recursive: true });
  const packageVersion = JSON.parse(
    readFileSync(join(grammarPackageDirectory, "package.json"), "utf8"),
  ).version;
  const sections = noticeSections();
  const fileNames = names.map((name) => `${name}.json`).sort();
  const lines = [
    `The grammars ${fileNames.join(", ")} are copied unchanged from tm-grammars ${packageVersion}.`,
    "",
    readFileSync(join(grammarPackageDirectory, "LICENSE"), "utf8").trimEnd(),
    "",
  ];
  for (const fileName of fileNames) {
    copyFileSync(join(grammarPackageDirectory, "grammars", fileName), join(grammarDirectory, fileName));
    const section = sections.find((candidate) => candidate.files.includes(fileName));
    if (!section) {
      throw new Error(`tm-grammars records no license for ${fileName}.`);
    }
    if (!lines.includes(section.text)) {
      lines.push(section.text, "");
    }
  }
  writeFileSync(join(grammarDirectory, "NOTICE"), lines.join("\n"));
}

/**
 * Loads every grammar in the tokenizer fixtures by scope name, in file name
 * order.
 *
 * @returns {Map<string, RegistryGrammar>} The grammars.
 */
function loadFixtureGrammars() {
  const grammarDirectory = join(tokenizerFixtureDirectory, "Grammars");
  const grammars = new Map();
  for (const fileName of readdirSync(grammarDirectory).sort()) {
    if (!fileName.endsWith(".json")) {
      continue;
    }
    const path = join(grammarDirectory, fileName);
    const content = readFileSync(path, "utf8");
    const grammar = JSON.parse(content);
    grammars.set(grammar.scopeName, { path, content, injectTo: grammar.injectTo ?? [] });
  }
  return grammars;
}

/**
 * Loads the Oniguruma WebAssembly module once.
 *
 * @returns {Promise<void>} Resolves when the module is ready.
 */
async function loadOniguruma() {
  const wasm = readFileSync(
    join(toolDirectory, "node_modules", "vscode-oniguruma", "release", "onig.wasm"),
  );
  await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
}

/**
 * Creates a registry that resolves grammars and injections the way Shiki does.
 *
 * Shiki injects a grammar into every scope whose dotted prefix the grammar
 * lists in `injectTo`, considering only the grammars it loaded.
 *
 * @param {Map<string, RegistryGrammar>} grammars The loadable grammars by scope, in priority order.
 * @returns {import("vscode-textmate").Registry} The registry.
 */
function createRegistry(grammars) {
  return new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: (patterns) => new oniguruma.OnigScanner(patterns),
      createOnigString: (text) => new oniguruma.OnigString(text),
    }),
    loadGrammar: async (scopeName) => {
      const grammar = grammars.get(scopeName);
      return grammar ? textmate.parseRawGrammar(grammar.content, grammar.path) : null;
    },
    getInjections: (scopeName) => {
      const parts = scopeName.split(".");
      const injections = [];
      for (let length = 1; length <= parts.length; length += 1) {
        const prefix = parts.slice(0, length).join(".");
        for (const [injector, grammar] of grammars) {
          if (grammar.injectTo.includes(prefix)) {
            injections.push(injector);
          }
        }
      }
      return injections;
    },
  });
}

/**
 * Converts a UTF-16 offset within a line to a UTF-8 offset.
 *
 * @param {string} line The line's text.
 * @param {number} offset The UTF-16 offset.
 * @returns {number} The UTF-8 offset.
 */
function utf8Offset(line, offset) {
  return Buffer.byteLength(line.slice(0, offset), "utf8");
}

/**
 * Tokenizes a sample and writes its reference tokens.
 *
 * Offsets are UTF-8 because the Swift engine searches UTF-8, and each end is
 * clipped to the line because the tokenizer appends a newline.
 *
 * @param {import("vscode-textmate").Registry} registry The registry to load the grammar from.
 * @param {string} scopeName The root scope of the grammar.
 * @param {string} samplePath The sample to tokenize.
 * @param {string} referencePath The reference file to write.
 * @returns {Promise<number>} The number of tokens written.
 */
async function writeReference(registry, scopeName, samplePath, referencePath) {
  const grammar = await registry.loadGrammar(scopeName);
  if (!grammar) {
    throw new Error(`No grammar is registered for ${scopeName}.`);
  }
  let state = textmate.INITIAL;
  const lines = readFileSync(samplePath, "utf8")
    .split("\n")
    .map((rawLine) => {
      const line = rawLine.endsWith("\r") ? rawLine.slice(0, -1) : rawLine;
      const result = grammar.tokenizeLine(line, state);
      state = result.ruleStack;
      return result.tokens.map((token) => [
        utf8Offset(line, Math.min(token.startIndex, line.length)),
        utf8Offset(line, Math.min(token.endIndex, line.length)),
        token.scopes,
      ]);
    });
  const body = lines.map((tokens) => `    ${JSON.stringify(tokens)}`).join(",\n");
  mkdirSync(dirname(referencePath), { recursive: true });
  writeFileSync(
    referencePath,
    `{\n  "scopeName": ${JSON.stringify(scopeName)},\n  "lines": [\n${body}\n  ]\n}\n`,
  );
  return lines.reduce((total, tokens) => total + tokens.length, 0);
}

/**
 * Writes the references of the tokenizer fixtures named in their manifest.
 */
async function generateTokenizerReferences() {
  const manifest = JSON.parse(
    readFileSync(join(tokenizerFixtureDirectory, "manifest.json"), "utf8"),
  );
  if (manifest.schemaVersion !== 1) {
    throw new Error(`Unsupported manifest schema ${manifest.schemaVersion}.`);
  }
  copyPackageGrammars(manifest.packageGrammars);
  const registry = createRegistry(loadFixtureGrammars());
  try {
    for (const entry of manifest.cases) {
      const count = await writeReference(
        registry,
        entry.scopeName,
        join(tokenizerFixtureDirectory, entry.sample),
        join(tokenizerFixtureDirectory, "References", `${entry.name}.json`),
      );
      console.log(`${entry.name}: ${count} tokens`);
    }
  } finally {
    registry.dispose();
  }
}

/**
 * Writes a reference for every language in the grammar pack.
 *
 * Each language sees only the grammars in its closure, sorted by name, which
 * is the order the Swift pack reader uses.
 */
async function generatePackReferences() {
  const model = loadPackModel();
  const grammarsByName = new Map(model.grammars.map((grammar) => [grammar.name, grammar]));
  for (const language of model.languages) {
    const visible = new Map();
    for (const name of language.closure) {
      const grammar = grammarsByName.get(name);
      visible.set(grammar.scopeName, {
        path: `${name}.json`,
        content: grammar.bytes.toString("utf8"),
        injectTo: grammar.injectTo,
      });
    }
    const registry = createRegistry(visible);
    try {
      const count = await writeReference(
        registry,
        grammarsByName.get(language.grammar).scopeName,
        join(packFixtureDirectory, "Samples", `${language.id}.txt`),
        join(packFixtureDirectory, "References", `${language.id}.json`),
      );
      console.log(`${language.id}: ${count} tokens`);
    } finally {
      registry.dispose();
    }
  }
}

await loadOniguruma();
await generateTokenizerReferences();
await generatePackReferences();
