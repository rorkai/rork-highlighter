import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import oniguruma from "vscode-oniguruma";
import textmate from "vscode-textmate";

/**
 * The tool's own directory locates its pinned dependencies.
 */
const toolDirectory = dirname(fileURLToPath(import.meta.url));

/**
 * The repository root anchors the default fixture directory.
 */
const repositoryRoot = resolve(toolDirectory, "..", "..");

/**
 * The fixture directory may be overridden by passing it as the only argument.
 */
const fixtureDirectory = resolve(
  process.argv[2] ?? join(repositoryRoot, "Tests", "RorkHighlighterTests", "Fixtures", "TextMate"),
);

/**
 * The tm-grammars package holds the published grammars and their notices.
 */
const grammarPackageDirectory = join(toolDirectory, "node_modules", "tm-grammars");

/**
 * Describes the fixture manifest.
 *
 * @typedef {object} Manifest
 * @property {number} schemaVersion This identifies the supported manifest format.
 * @property {string[]} packageGrammars These name tm-grammars files copied into the fixtures.
 * @property {ManifestCase[]} cases These pair a sample with the grammar that tokenizes it.
 */

/**
 * Describes one reference case.
 *
 * @typedef {object} ManifestCase
 * @property {string} name This names the reference file.
 * @property {string} scopeName This is the root scope of the grammar to use.
 * @property {string} sample This is the sample path relative to the fixture directory.
 */

/**
 * Reads and validates the manifest.
 *
 * @returns {Manifest} The parsed manifest.
 */
function readManifest() {
  const manifest = JSON.parse(readFileSync(join(fixtureDirectory, "manifest.json"), "utf8"));
  if (manifest.schemaVersion !== 1) {
    throw new Error(`Unsupported manifest schema ${manifest.schemaVersion}.`);
  }
  return manifest;
}

/**
 * Copies the named tm-grammars files unchanged and writes their notices.
 *
 * @param {string[]} names The grammar names, such as `json`.
 */
function copyPackageGrammars(names) {
  const grammarDirectory = join(fixtureDirectory, "Grammars");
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
 * Splits the tm-grammars notice into one section per license.
 *
 * @returns {{ files: string[], text: string }[]} The sections with the files each covers.
 */
function noticeSections() {
  const notice = readFileSync(join(grammarPackageDirectory, "NOTICE"), "utf8");
  return notice
    .split(/^=+$/m)
    .slice(1)
    .map((block) => {
      const text = block.trim();
      const filesLine = text.split("\n").find((line) => line.startsWith("Files:")) ?? "";
      const files = filesLine
        .slice("Files:".length)
        .split(",")
        .map((file) => file.trim())
        .filter(Boolean);
      return { files, text };
    });
}

/**
 * Loads every grammar in the fixture directory by scope name.
 *
 * @returns {Map<string, { path: string, content: string, injectTo: string[] }>} The grammars.
 */
function loadGrammars() {
  const grammarDirectory = join(fixtureDirectory, "Grammars");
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
 * Creates a registry that resolves grammars and injections the way Shiki does.
 *
 * Shiki injects a grammar into every scope whose dotted prefix the grammar
 * lists in `injectTo`, so the fixtures follow the same rule.
 *
 * @param {Map<string, { path: string, content: string, injectTo: string[] }>} grammars The grammars by scope.
 * @returns {Promise<import("vscode-textmate").Registry>} The registry.
 */
async function createRegistry(grammars) {
  const wasm = readFileSync(
    join(toolDirectory, "node_modules", "vscode-oniguruma", "release", "onig.wasm"),
  );
  await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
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
 * Tokenizes a sample and returns one token list per line.
 *
 * Offsets are UTF-8 because the Swift engine searches UTF-8, and each end is
 * clipped to the line because the tokenizer appends a newline.
 *
 * @param {import("vscode-textmate").IGrammar} grammar The compiled grammar.
 * @param {string} text The sample text.
 * @returns {[number, number, string[]][][]} The tokens of each line.
 */
function tokenize(grammar, text) {
  let state = textmate.INITIAL;
  return text.split("\n").map((rawLine) => {
    const line = rawLine.endsWith("\r") ? rawLine.slice(0, -1) : rawLine;
    const result = grammar.tokenizeLine(line, state);
    state = result.ruleStack;
    return result.tokens.map((token) => [
      utf8Offset(line, Math.min(token.startIndex, line.length)),
      utf8Offset(line, Math.min(token.endIndex, line.length)),
      token.scopes,
    ]);
  });
}

/**
 * Writes the reference tokens of every manifest case.
 */
async function main() {
  const manifest = readManifest();
  copyPackageGrammars(manifest.packageGrammars);
  const grammars = loadGrammars();
  const registry = await createRegistry(grammars);
  const referenceDirectory = join(fixtureDirectory, "References");
  mkdirSync(referenceDirectory, { recursive: true });
  for (const entry of manifest.cases) {
    const grammar = await registry.loadGrammar(entry.scopeName);
    if (!grammar) {
      throw new Error(`No grammar is registered for ${entry.scopeName}.`);
    }
    const text = readFileSync(join(fixtureDirectory, entry.sample), "utf8");
    const lines = tokenize(grammar, text);
    const body = lines.map((tokens) => `    ${JSON.stringify(tokens)}`).join(",\n");
    writeFileSync(
      join(referenceDirectory, `${entry.name}.json`),
      `{\n  "scopeName": ${JSON.stringify(entry.scopeName)},\n  "lines": [\n${body}\n  ]\n}\n`,
    );
    console.log(`${basename(entry.sample)}: ${lines.length} lines`);
  }
}

await main();
