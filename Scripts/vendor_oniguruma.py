#!/usr/bin/env python3
"""Updates and verifies the vendored Oniguruma regular expression library."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tarfile
import tempfile
import urllib.request


# The repository root contains the lock and the vendored target.
REPOSITORY_ROOT = Path(__file__).resolve().parent.parent

# The lock records the pinned release and the bytes copied from it.
LOCK_PATH = REPOSITORY_ROOT / "Oniguruma.lock.json"

# The notices document must name the pinned release.
NOTICES_PATH = REPOSITORY_ROOT / "THIRD_PARTY_NOTICES.md"

# The Clang target that compiles the vendored sources.
TARGET_PATH = Path("Sources/COniguruma")

# The pinned upstream release.
VERSION = "6.9.10"

# The release archive published by the upstream project.
ARCHIVE_URL = (
    "https://github.com/kkos/oniguruma/releases/download/"
    f"v{VERSION}/onig-{VERSION}.tar.gz"
)

# The SHA-256 digest that upstream publishes beside the release archive.
ARCHIVE_SHA256 = (
    "2a5cfc5ae259e4e97f86b68dfffc152cdaffe94e2060b770cb827238d769fc05"
)

# The archive members copied into the target, keyed by their destination.
#
# Only the UTF-8 and ASCII encodings are compiled. The Unicode data files are
# included by unicode.c rather than compiled on their own.
VENDORED_FILES = {
    "COPYING": "COPYING",
    "include/oniguruma.h": "src/oniguruma.h",
    "src/ascii.c": "src/ascii.c",
    "src/regcomp.c": "src/regcomp.c",
    "src/regenc.c": "src/regenc.c",
    "src/regenc.h": "src/regenc.h",
    "src/regerror.c": "src/regerror.c",
    "src/regexec.c": "src/regexec.c",
    "src/regint.h": "src/regint.h",
    "src/regparse.c": "src/regparse.c",
    "src/regparse.h": "src/regparse.h",
    "src/regsyntax.c": "src/regsyntax.c",
    "src/regtrav.c": "src/regtrav.c",
    "src/regversion.c": "src/regversion.c",
    "src/st.c": "src/st.c",
    "src/st.h": "src/st.h",
    "src/unicode.c": "src/unicode.c",
    "src/unicode_egcb_data.c": "src/unicode_egcb_data.c",
    "src/unicode_fold1_key.c": "src/unicode_fold1_key.c",
    "src/unicode_fold2_key.c": "src/unicode_fold2_key.c",
    "src/unicode_fold3_key.c": "src/unicode_fold3_key.c",
    "src/unicode_fold_data.c": "src/unicode_fold_data.c",
    "src/unicode_property_data.c": "src/unicode_property_data.c",
    "src/unicode_property_data_posix.c": "src/unicode_property_data_posix.c",
    "src/unicode_unfold_key.c": "src/unicode_unfold_key.c",
    "src/unicode_wb_data.c": "src/unicode_wb_data.c",
    "src/utf8.c": "src/utf8.c",
}

# Downloads fail instead of hanging indefinitely.
DOWNLOAD_TIMEOUT_SECONDS = 300


def parse_arguments() -> argparse.Namespace:
    """Parses the update mode requested by the maintainer."""
    parser = argparse.ArgumentParser(
        description="Updates or verifies the vendored Oniguruma sources."
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="Downloads the pinned release and replaces the vendored files.",
    )
    return parser.parse_args()


def sha256_bytes(data: bytes) -> str:
    """Returns the lowercase SHA-256 digest of a byte string."""
    return hashlib.sha256(data).hexdigest()


def download_archive(destination: Path) -> None:
    """Downloads the release archive and rejects unexpected bytes."""
    with urllib.request.urlopen(
        ARCHIVE_URL, timeout=DOWNLOAD_TIMEOUT_SECONDS
    ) as response:
        data = response.read()
    digest = sha256_bytes(data)
    if digest != ARCHIVE_SHA256:
        raise ValueError(
            f"The Oniguruma archive digest is {digest}, "
            f"expected {ARCHIVE_SHA256}."
        )
    destination.write_bytes(data)


def update_sources() -> None:
    """Replaces the vendored files with the pinned release and rewrites the lock."""
    with tempfile.TemporaryDirectory() as temporary_directory:
        temporary_root = Path(temporary_directory)
        archive_path = temporary_root / "oniguruma.tar.gz"
        download_archive(archive_path)
        prefix = f"onig-{VERSION}/"
        with tarfile.open(archive_path, "r:gz") as archive:
            members = {member.name: member for member in archive.getmembers()}
            for destination, source in VENDORED_FILES.items():
                member = members.get(prefix + source)
                if member is None or not member.isfile():
                    raise ValueError(f"The archive does not contain {source}.")
                extracted = archive.extractfile(member)
                if extracted is None:
                    raise ValueError(f"The archive member {source} is unreadable.")
                output_path = REPOSITORY_ROOT / TARGET_PATH / destination
                output_path.parent.mkdir(parents=True, exist_ok=True)
                with output_path.open("wb") as output:
                    shutil.copyfileobj(extracted, output)
    write_lock()


def vendored_digests() -> dict[str, str]:
    """Returns the digest of every vendored file currently on disk."""
    digests: dict[str, str] = {}
    for destination in sorted(VENDORED_FILES):
        path = REPOSITORY_ROOT / TARGET_PATH / destination
        if path.is_file():
            digests[str(TARGET_PATH / destination)] = sha256_bytes(
                path.read_bytes()
            )
    return digests


def write_lock() -> None:
    """Records the pinned release and the digest of every vendored file."""
    lock = {
        "schemaVersion": 1,
        "version": VERSION,
        "archiveURL": ARCHIVE_URL,
        "archiveSHA256": ARCHIVE_SHA256,
        "files": vendored_digests(),
    }
    LOCK_PATH.write_text(
        json.dumps(lock, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )


def verify_sources() -> list[str]:
    """Returns every way the vendored files differ from the lock."""
    if not LOCK_PATH.exists():
        return ["Oniguruma.lock.json is missing."]
    lock = json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    failures: list[str] = []
    if lock.get("schemaVersion") != 1:
        failures.append("Oniguruma.lock.json uses an unsupported schema version.")
    if lock.get("version") != VERSION:
        failures.append("Oniguruma.lock.json records a different version.")
    if lock.get("archiveSHA256") != ARCHIVE_SHA256:
        failures.append("Oniguruma.lock.json records a different archive.")
    if lock.get("archiveURL") != ARCHIVE_URL:
        failures.append("Oniguruma.lock.json records a different archive URL.")

    expected = lock.get("files")
    if not isinstance(expected, dict):
        return [*failures, "Oniguruma.lock.json has no file digests."]
    actual = vendored_digests()
    for path in sorted(set(expected).difference(actual)):
        failures.append(f"Vendored file '{path}' is missing.")
    for path in sorted(set(actual).difference(expected)):
        failures.append(f"Vendored file '{path}' is not recorded in the lock.")
    for path in sorted(set(actual).intersection(expected)):
        if actual[path] != expected[path]:
            failures.append(f"Vendored file '{path}' has modified bytes.")

    notices = NOTICES_PATH.read_text(encoding="utf-8")
    if f"Oniguruma {VERSION}" not in notices:
        failures.append(f"THIRD_PARTY_NOTICES.md omits Oniguruma {VERSION}.")
    if ARCHIVE_SHA256 not in notices:
        failures.append("THIRD_PARTY_NOTICES.md omits the archive digest.")
    license_text = (REPOSITORY_ROOT / TARGET_PATH / "COPYING").read_text(
        encoding="utf-8"
    )
    # The notice quotes the license from its copyright line, without the
    # file's own heading, and may wrap it differently.
    license_body = " ".join(license_text[license_text.index("Copyright"):].split())
    section_start = notices.find("## Oniguruma")
    section_end = notices.find("\n## ", section_start + 1)
    section = notices[section_start:] if section_end < 0 else notices[section_start:section_end]
    if section_start < 0 or license_body not in " ".join(section.split()):
        failures.append(
            "THIRD_PARTY_NOTICES.md does not quote Oniguruma's license in full."
        )
    return failures


def main() -> int:
    """Updates or verifies the vendored sources and returns an exit status."""
    arguments = parse_arguments()
    if arguments.update:
        update_sources()
        return 0
    failures = verify_sources()
    if failures:
        print("The vendored Oniguruma sources are out of date:", file=sys.stderr)
        for failure in failures:
            print(f"  {failure}", file=sys.stderr)
        return 1
    print(f"Verified Oniguruma {VERSION}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
