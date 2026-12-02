#!/usr/bin/env python3
"""Verifies the TextMate grammar pack against its lock without network access."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import struct
import sys
import zlib


# The repository root contains the lock, the pack, and the licenses.
REPOSITORY_ROOT = Path(__file__).resolve().parent.parent

# The lock records every packed grammar and the pack's digest.
LOCK_PATH = REPOSITORY_ROOT / "TextMateGrammars.lock.json"

# The manifest names the languages the pack must contain.
MANIFEST_PATH = REPOSITORY_ROOT / "TextMateGrammars.json"

# The retained licenses of the packed grammars.
LICENSE_DIRECTORY = REPOSITORY_ROOT / "ThirdPartyLicenses" / "TextMate"

# The notices document must name the grammar source and its version.
NOTICES_PATH = REPOSITORY_ROOT / "THIRD_PARTY_NOTICES.md"

# The first bytes of every pack.
PACK_MAGIC = b"RHTMGP01"


def sha256(data: bytes) -> str:
    """Returns the lowercase SHA-256 digest of a byte string."""
    return hashlib.sha256(data).hexdigest()


def read_pack(path: Path) -> tuple[dict, bytes]:
    """Returns a pack's index and the payload that follows it."""
    data = path.read_bytes()
    if not data.startswith(PACK_MAGIC):
        raise ValueError("The grammar pack has an unknown format.")
    (index_length,) = struct.unpack_from("<I", data, len(PACK_MAGIC))
    index_start = len(PACK_MAGIC) + 4
    index = json.loads(data[index_start : index_start + index_length])
    return index, data[index_start + index_length :]


def verify() -> list[str]:
    """Returns every way the pack, licenses, or notices differ from the lock."""
    if not LOCK_PATH.exists():
        return ["TextMateGrammars.lock.json is missing."]
    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    failures: list[str] = []
    if lock.get("schemaVersion") != 1:
        failures.append("TextMateGrammars.lock.json uses an unsupported schema.")
    if lock["package"]["version"] != manifest["source"]["version"]:
        failures.append("The lock and the manifest pin different tm-grammars versions.")

    pack_path = REPOSITORY_ROOT / lock["pack"]["path"]
    if not pack_path.is_file():
        return [*failures, f"{lock['pack']['path']} is missing."]
    if sha256(pack_path.read_bytes()) != lock["pack"]["sha256"]:
        failures.append("The grammar pack differs from the lock.")
    index, payload = read_pack(pack_path)

    locked = {grammar["name"]: grammar for grammar in lock["grammars"]}
    packed = {grammar["name"]: grammar for grammar in index["grammars"]}
    if set(locked) != set(packed):
        failures.append("The pack and the lock list different grammars.")
    for name in sorted(set(locked) & set(packed)):
        entry = packed[name]
        stream = payload[entry["offset"] : entry["offset"] + entry["compressedLength"]]
        try:
            grammar = zlib.decompress(stream)
        except zlib.error:
            failures.append(f"The packed grammar '{name}' does not inflate.")
            continue
        if len(grammar) != entry["length"] or sha256(grammar) != locked[name]["sha256"]:
            failures.append(f"The packed grammar '{name}' differs from the lock.")
        if entry["scopeName"] != locked[name]["scopeName"]:
            failures.append(f"The packed grammar '{name}' has another scope.")

    metadata_keys = ("id", "displayName", "aliases", "fileExtensions", "filenames", "grammar")
    expected_languages = [
        {key: language.get(key, []) for key in metadata_keys} for language in manifest["languages"]
    ]
    packed_languages = [
        {key: language.get(key) for key in metadata_keys} for language in index["languages"]
    ]
    if expected_languages != packed_languages:
        failures.append("The pack's languages differ from TextMateGrammars.json.")

    licenses = lock["licenses"]
    present = (
        {path.name for path in LICENSE_DIRECTORY.iterdir() if path.is_file()}
        if LICENSE_DIRECTORY.is_dir()
        else set()
    )
    for name in sorted(set(licenses) - present):
        failures.append(f"Retained license '{name}' is missing.")
    for name in sorted(present - set(licenses)):
        failures.append(f"Retained license '{name}' is not recorded in the lock.")
    for name in sorted(set(licenses) & present):
        if sha256((LICENSE_DIRECTORY / name).read_bytes()) != licenses[name]:
            failures.append(f"Retained license '{name}' has modified bytes.")

    notices = NOTICES_PATH.read_text(encoding="utf-8")
    if f"tm-grammars {lock['package']['version']}" not in notices:
        failures.append("THIRD_PARTY_NOTICES.md omits the tm-grammars version.")
    for name, grammar in sorted(locked.items()):
        if grammar["upstreamSource"] and f"`{name}`" not in notices:
            failures.append(f"THIRD_PARTY_NOTICES.md omits the grammar '{name}'.")
    return failures


def main() -> int:
    """Verifies the pack and returns an exit status."""
    failures = verify()
    if failures:
        print("The TextMate grammar pack is out of date:", file=sys.stderr)
        for failure in failures:
            print(f"  {failure}", file=sys.stderr)
        return 1
    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    print(
        f"Verified {len(lock['grammars'])} TextMate grammars from "
        f"tm-grammars {lock['package']['version']}."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
