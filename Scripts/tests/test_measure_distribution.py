"""Tests deterministic helpers used by distribution measurements."""

from pathlib import Path
import tempfile
import unittest

from Scripts import measure_distribution


class DistributionMeasurementTests(unittest.TestCase):
    """Verifies file and artifact size aggregation."""

    def test_rejects_missing_source_directory(self) -> None:
        """Fails when a configured source directory does not exist."""
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / "missing"

            with self.assertRaises(FileNotFoundError):
                measure_distribution.measure_files(missing)

    def test_measures_selected_source_files(self) -> None:
        """Counts only requested suffixes and handles a final partial line."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "regexec.c").write_bytes(b"one\ntwo\n")
            (root / "regcomp.c").write_bytes(b"three")
            (root / "ignored.txt").write_bytes(b"ignored\n")

            measurements = measure_distribution.measure_files(
                root,
                frozenset({".c"}),
            )

        self.assertEqual(measurements.file_count, 2)
        self.assertEqual(measurements.byte_count, 13)
        self.assertEqual(measurements.line_count, 3)

    def test_sums_only_the_target_object_files(self) -> None:
        """Counts both build system layouts and excludes other targets."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            oniguruma_build = root / "COniguruma.build"
            oniguruma_build.mkdir()
            (oniguruma_build / "regexec.c.o").write_bytes(b"12345")
            swift_build = root / "COniguruma-t.build"
            swift_build.mkdir()
            (swift_build / "regcomp.o").write_bytes(b"123")
            other_build = root / "RorkHighlighter.build"
            other_build.mkdir()
            (other_build / "Highlighter.swift.o").write_bytes(b"1234567")

            byte_count = measure_distribution.target_object_bytes(
                root,
                "COniguruma",
            )

        self.assertEqual(byte_count, 8)

    def test_sums_matching_resource_bundles(self) -> None:
        """Includes package resources while ignoring unrelated bundles."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            matching = root / "rork-highlighter_RorkHighlighter.bundle"
            matching.mkdir()
            (matching / "Grammars.pack").write_bytes(b"123456")
            unrelated = root / "Other.bundle"
            unrelated.mkdir()
            (unrelated / "resource.txt").write_bytes(b"123456789")

            byte_count = measure_distribution.resource_bundle_bytes(root)

        self.assertEqual(byte_count, 6)


if __name__ == "__main__":
    unittest.main()
