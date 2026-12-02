import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { deflateSync } from "node:zlib";
import { grammarPackageDirectory, loadPackModel, repositoryRoot } from "./pack-model.mjs";

/**
 * The pack resource that the Swift package loads at run time.
 */
const packPath = join(repositoryRoot, "Sources", "RorkHighlighter", "Resources", "TextMate", "Grammars.pack");

/**
 * The directory of retained grammar licenses, which this tool owns entirely.
 */
const licenseDirectory = join(repositoryRoot, "ThirdPartyLicenses", "TextMate");

/**
 * The lock that records every packed grammar and the pack's digest.
 */
const lockPath = join(repositoryRoot, "TextMateGrammars.lock.json");

/**
 * The notices document whose TextMate section this tool maintains.
 */
const noticesPath = join(repositoryRoot, "THIRD_PARTY_NOTICES.md");

/**
 * Marks the start of the generated section in the notices document.
 */
const noticesStart = "<!-- textmate-grammars:start -->";

/**
 * Marks the end of the generated section in the notices document.
 */
const noticesEnd = "<!-- textmate-grammars:end -->";

/**
 * Identifies the pack format in the first bytes of the resource.
 */
const packMagic = Buffer.from("RHTMGP01", "ascii");

/**
 * Returns the lowercase SHA-256 digest of some bytes.
 *
 * @param {Buffer | string} bytes The bytes to hash.
 * @returns {string} The digest.
 */
function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

/**
 * Writes a file, creating its directory first.
 *
 * @param {string} path The file to write.
 * @param {Buffer | string} contents The contents.
 */
function write(path, contents) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, contents);
}

/**
 * Builds the pack, the retained licenses, and the lock.
 *
 * The pack starts with an eight-byte magic and a little-endian 32-bit index
 * length. A JSON index follows, then one zlib stream per grammar, so a
 * reader inflates only the grammars a document needs.
 */
function main() {
  const model = loadPackModel();

  const streams = [];
  const indexGrammars = [];
  let offset = 0;
  for (const grammar of model.grammars) {
    const compressed = deflateSync(grammar.bytes, { level: 9 });
    streams.push(compressed);
    indexGrammars.push({
      name: grammar.name,
      scopeName: grammar.scopeName,
      offset,
      compressedLength: compressed.length,
      length: grammar.bytes.length,
      injectTo: grammar.injectTo,
    });
    offset += compressed.length;
  }
  const index = Buffer.from(
    JSON.stringify({ schemaVersion: 1, grammars: indexGrammars, languages: model.languages }),
  );
  const header = Buffer.alloc(4);
  header.writeUInt32LE(index.length);
  const pack = Buffer.concat([packMagic, header, index, ...streams]);
  write(packPath, pack);

  rmSync(licenseDirectory, { recursive: true, force: true });
  const packageLicense = readFileSync(join(grammarPackageDirectory, "LICENSE"));
  write(join(licenseDirectory, "tm-grammars.txt"), packageLicense);
  const licenseFiles = { "tm-grammars.txt": sha256(packageLicense) };
  for (const grammar of model.grammars) {
    if (grammar.license) {
      const fileName = `${grammar.name}.txt`;
      write(join(licenseDirectory, fileName), grammar.license.text);
      licenseFiles[fileName] = sha256(grammar.license.text);
    }
  }

  const lock = {
    schemaVersion: 1,
    package: { name: "tm-grammars", version: model.packageVersion },
    pack: { path: "Sources/RorkHighlighter/Resources/TextMate/Grammars.pack", sha256: sha256(pack) },
    grammars: model.grammars.map((grammar) => ({
      name: grammar.name,
      scopeName: grammar.scopeName,
      sha256: sha256(grammar.bytes),
      license: grammar.license?.spdx ?? "Authored in this repository",
      licenseSource: grammar.license?.source ?? null,
      upstreamSource: grammar.upstreamSource,
    })),
    licenses: licenseFiles,
  };
  write(lockPath, `${JSON.stringify(lock, null, 2)}\n`);
  writeNotices(model);

  const rawBytes = model.grammars.reduce((total, grammar) => total + grammar.bytes.length, 0);
  console.log(
    `Packed ${model.grammars.length} grammars for ${model.languages.length} languages, ` +
      `${rawBytes} bytes into ${pack.length}.`,
  );
}

/**
 * Replaces the TextMate section of the notices document.
 *
 * @param {import("./pack-model.mjs").PackModel} model The resolved pack.
 */
function writeNotices(model) {
  const rows = model.grammars
    .filter((grammar) => grammar.license)
    .map(
      (grammar) =>
        `| \`${grammar.name}\` | ${grammar.upstreamSource} | ${grammar.license.spdx} | ` +
        `\`ThirdPartyLicenses/TextMate/${grammar.name}.txt\` |`,
    );
  const section = [
    noticesStart,
    "",
    "## TextMate grammars",
    "",
    `Rork Highlighter bundles TextMate grammars from tm-grammars ${model.packageVersion}`,
    "(https://github.com/shikijs/textmate-grammars-themes), which collects them as",
    "JSON for Shiki. tm-grammars is licensed under MIT, Copyright (c) 2021 Pine Wu",
    "and Copyright (c) 2023 Anthony Fu, and its license is retained in",
    "`ThirdPartyLicenses/TextMate/tm-grammars.txt`.",
    "",
    "`Sources/RorkHighlighter/Resources/TextMate/Grammars.pack` stores each grammar",
    "unchanged and compressed, and `TextMateGrammars.lock.json` records the SHA-256",
    "digest of every grammar. Each grammar remains under its own license.",
    "",
    "| Grammar | Upstream source | License | Retained license |",
    "| --- | --- | --- | --- |",
    ...rows,
    "",
    "tm-grammars records no license for the TOML grammar. Its upstream bundle's",
    "README grants permission to copy, use, modify, sell and distribute it",
    "(2026-12-02). The YAML grammar's upstream directory places it under MIT in",
    "`Syntaxes/YAML-license.txt` (2026-12-02). The retained files quote both texts.",
    "",
    "The JSDoc and Markdown Inline grammars are written in this repository and",
    "reuse rules of the JavaScript and Markdown grammars.",
    "",
    noticesEnd,
  ].join("\n");
  const notices = readFileSync(noticesPath, "utf8");
  const start = notices.indexOf(noticesStart);
  const end = notices.indexOf(noticesEnd);
  if (start === -1 || end === -1) {
    throw new Error("THIRD_PARTY_NOTICES.md has no TextMate grammar markers.");
  }
  writeFileSync(noticesPath, notices.slice(0, start) + section + notices.slice(end + noticesEnd.length));
}

main();
