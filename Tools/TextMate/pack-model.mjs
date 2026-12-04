import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { grammars as packageGrammars, injections as packageInjections } from "tm-grammars";

/**
 * The tool's own directory locates its pinned dependencies.
 */
export const toolDirectory = dirname(fileURLToPath(import.meta.url));

/**
 * The repository root anchors the manifest and the generated outputs.
 */
export const repositoryRoot = resolve(toolDirectory, "..", "..");

/**
 * The tm-grammars package holds the published grammars and their notices.
 */
export const grammarPackageDirectory = join(toolDirectory, "node_modules", "tm-grammars");

/**
 * Licenses that allow commercial redistribution without copyleft terms.
 *
 * `LicenseRef-TextMate-Bundle` names the grant in the README of TextMate's
 * own bundles, which permits copying, use, modification, sale and
 * distribution with no conditions.
 */
const permissiveLicenses = new Set([
  "0BSD",
  "Apache-2.0",
  "BSD-2-Clause",
  "BSD-3-Clause",
  "ISC",
  "LicenseRef-TextMate-Bundle",
  "MIT",
  "Unlicense",
  "Zlib",
]);

/**
 * Describes one grammar that the pack may contain.
 *
 * @typedef {object} PackGrammar
 * @property {string} name This is the tm-grammars name, such as `shellscript`.
 * @property {string} scopeName This is the grammar's root scope.
 * @property {Buffer} bytes These are the grammar's JSON bytes.
 * @property {string[]} embedded These name the grammars it embeds.
 * @property {string[]} injectTo These are the scopes it injects itself into.
 * @property {{ spdx: string, source: string, text: string } | null} license This is the grammar's license, or `null` for grammars authored in this repository.
 * @property {string | null} upstreamSource This is the upstream file the grammar was converted from.
 */

/**
 * Describes one language as the Swift package reads it from the pack index.
 *
 * @typedef {object} PackLanguage
 * @property {string} id This is the canonical language identifier.
 * @property {string} displayName This is the name shown to people.
 * @property {string[]} aliases These are other identifiers callers may use.
 * @property {string[]} fileExtensions These are lowercase extensions without a period.
 * @property {string[]} filenames These are exact filenames that select the language.
 * @property {string} grammar This names the language's grammar.
 * @property {string[]} closure These name the grammars the language may load, sorted.
 */

/**
 * Describes the pack's languages and grammars after the closure is resolved.
 *
 * @typedef {object} PackModel
 * @property {string} packageVersion This is the tm-grammars version the grammars come from.
 * @property {PackGrammar[]} grammars These are the packed grammars sorted by name.
 * @property {PackLanguage[]} languages These describe each language, its grammar, and the grammars it may load.
 */

/**
 * Reads the manifest and resolves every language's grammar closure.
 *
 * A language loads its own grammar and, transitively, the grammars it embeds
 * when they belong to another bundled language or are listed as supporting
 * grammars. This matches what Shiki loads for one language, so injections
 * from unrelated languages never apply.
 *
 * @returns {PackModel} The resolved pack.
 */
export function loadPackModel() {
  const manifest = JSON.parse(readFileSync(join(repositoryRoot, "TextMateGrammars.json"), "utf8"));
  if (manifest.schemaVersion !== 1) {
    throw new Error(`Unsupported manifest schema ${manifest.schemaVersion}.`);
  }
  const packageVersion = JSON.parse(
    readFileSync(join(grammarPackageDirectory, "package.json"), "utf8"),
  ).version;
  if (packageVersion !== manifest.source.version) {
    throw new Error(
      `tm-grammars ${packageVersion} is installed, but the manifest pins ${manifest.source.version}.`,
    );
  }

  const notices = noticeSections();
  const overrides = new Map(manifest.licenseOverrides.map((entry) => [entry.grammar, entry]));
  const published = new Map(
    [...packageGrammars, ...packageInjections].map((entry) => [entry.name, entry]),
  );
  const authored = new Map(manifest.authoredGrammars.map((entry) => [entry.name, entry]));

  /**
   * Returns a grammar's bytes and metadata.
   *
   * @param {string} name The grammar name.
   * @returns {PackGrammar} The grammar.
   */
  function describe(name) {
    const own = authored.get(name);
    if (own) {
      return {
        name,
        scopeName: own.grammar.scopeName,
        bytes: Buffer.from(JSON.stringify(own.grammar)),
        embedded: own.embedded,
        injectTo: own.grammar.injectTo ?? [],
        license: null,
        upstreamSource: null,
      };
    }
    const metadata = published.get(name);
    if (!metadata) {
      throw new Error(`tm-grammars has no grammar named ${name}.`);
    }
    const bytes = readFileSync(join(grammarPackageDirectory, "grammars", `${name}.json`));
    return {
      name,
      scopeName: metadata.scopeName,
      bytes,
      embedded: metadata.embedded ?? [],
      injectTo: JSON.parse(bytes.toString("utf8")).injectTo ?? [],
      license: licenseFor(name, metadata, notices, overrides),
      upstreamSource: metadata.source,
    };
  }

  const allowed = new Set([
    ...manifest.languages.map((language) => language.grammar),
    ...manifest.supportingGrammars,
  ]);
  const described = new Map();
  const languages = manifest.languages.map((language) => {
    const closure = new Set();
    const pending = [language.grammar];
    while (pending.length > 0) {
      const name = pending.pop();
      if (closure.has(name)) {
        continue;
      }
      closure.add(name);
      if (!described.has(name)) {
        described.set(name, describe(name));
      }
      for (const embedded of described.get(name).embedded) {
        if (allowed.has(embedded)) {
          pending.push(embedded);
        }
      }
    }
    return {
      id: language.id,
      displayName: language.displayName,
      aliases: language.aliases ?? [],
      fileExtensions: language.fileExtensions ?? [],
      filenames: language.filenames ?? [],
      grammar: language.grammar,
      closure: [...closure].sort(),
    };
  });

  return {
    packageVersion,
    grammars: [...described.values()].sort((a, b) => a.name.localeCompare(b.name)),
    languages,
  };
}

/**
 * Finds a published grammar's license and rejects anything not permissive.
 *
 * @param {string} name The grammar name.
 * @param {object} metadata The tm-grammars metadata.
 * @param {{ files: string[], text: string }[]} notices The tm-grammars notice sections.
 * @param {Map<string, object>} overrides Licenses recorded in the manifest.
 * @returns {{ spdx: string, source: string, text: string }} The license.
 */
function licenseFor(name, metadata, notices, overrides) {
  const override = overrides.get(name);
  if (override) {
    if (!permissiveLicenses.has(override.spdx)) {
      throw new Error(`${name} is licensed under ${override.spdx}.`);
    }
    return {
      spdx: override.spdx,
      source: override.source,
      text: readFileSync(join(repositoryRoot, override.text), "utf8"),
    };
  }
  if (!permissiveLicenses.has(metadata.license)) {
    throw new Error(`${name} is licensed under ${metadata.license ?? "no recorded license"}.`);
  }
  const section = notices.find((candidate) => candidate.files.includes(`${name}.json`));
  if (!section) {
    throw new Error(`tm-grammars records no license text for ${name}.`);
  }
  return { spdx: metadata.license, source: metadata.licenseUrl, text: `${section.text}\n` };
}

/**
 * Splits the tm-grammars notice into one section per license.
 *
 * @returns {{ files: string[], text: string }[]} The sections with the files each covers.
 */
export function noticeSections() {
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
