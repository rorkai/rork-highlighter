# Benchmarks

The benchmark package measures Rork Highlighter through its public API. It is
separate from the library package, so consumers do not resolve or build the
benchmark framework.

The suite uses the Ordo One Benchmark package at an exact version. It reports
wall-clock time, CPU time, allocation count, peak resident memory, and
throughput on macOS and Linux.

## Runtime measurements

Run every benchmark from the repository root.

```sh
make benchmark
```

Linux uses jemalloc-backed allocation metrics. Install its development headers
before building the benchmark package on Debian or Ubuntu.

```sh
sudo apt-get install libjemalloc-dev
```

Pass additional command-plugin arguments when a focused run is more useful.

```sh
make benchmark BENCHMARK_ARGUMENTS="--filter '.*Highlight/Swift.*'"
```

The suite generates its inputs before measurement begins. Swift fixtures cover
roughly 4 KiB, 128 KiB, and 1 MiB documents. The workloads include standard
catalog initialization, one-shot Swift highlighting, HTML with embedded
JavaScript and CSS, a fixed-width incremental edit, hierarchical theme resolution,
native attributed rendering, and incremental TextKit storage rendering where
those frameworks are available.

Incremental coverage includes fixed-width replacements near both ends of the
document and edits that alternate between shorter and longer text. The
variable-width workload exercises range rebasing for every retained span after
the edit.

Performance results should only be compared on the same hardware, operating
system, and Swift toolchain. The first benchmark PR deliberately records no
regression thresholds because a stable baseline must come from repeated runs on
a consistent host.

## Cross-library comparisons

The opt-in comparison package runs Rork Highlighter and other implementations
against byte-identical generated Swift documents. It remains separate from this
regression suite so ordinary builds do not resolve competitor dependencies.

```sh
make benchmark-comparison \
  COMPARISON_BENCHMARK_ARGUMENTS="--metric wallClock --time-units microseconds --no-progress"
```

The [comparison guide](Comparison/README.md) documents dependency pins, shared
fixture integrity, JavaScript measurements, workload boundaries, focused runs,
and reporting constraints.

## Distribution measurements

Measure a clean release build and its grammar, object, executable, and resource
footprints.

```sh
make measure-distribution
```

The measurement resolves dependencies before timing and then asks SwiftPM to
clean the probe package. Network fetches are therefore excluded from the build
duration while every compiled product is rebuilt.

The command emits sorted JSON with schema version 2. It contains the Git
revision, working-tree state, host and toolchain, and clean build duration. Its
size fields are `grammar_pack_bytes` for the compressed grammar pack,
`oniguruma_object_bytes` and `highlighter_object_bytes` for the compiled
objects of the two targets, `executable_bytes` for the linked probe,
`resource_bundle_bytes` for the bundled resources, and `linked_product_bytes`
for their sum. Save a result when an external system needs
to retain it.

```sh
python3 Scripts/measure_distribution.py \
    --output .build/distribution-metrics.json
```

The output path belongs under ignored build output unless a deliberate,
machine-qualified baseline is being reviewed.

### iOS application footprint

An application footprint compares two otherwise identical UIKit application
targets with an iOS 16 minimum deployment target. The control target has no
Rork Highlighter dependency. The other target constructs the standard catalog,
highlights Swift, and produces native attributed output. Both are generic arm64
Release archives with dead-code stripping, and the result is the increase from
the control target.

Rork Highlighter 0.3.0, which compiled a native parser for every language, was
measured this way on an Apple M5 Max with Xcode 26.6 and Swift 6.3.3. Its
stripped executable grew by 39.22 MiB and its ad hoc-signed bundle by
39.40 MiB, almost all of it parser tables. Encrypted application code does not
compress in an App Store download, which is why the TextMate engine keeps its
grammars in one compressed resource and its code independent of the language
count.

Apple documents that local application bundles, archives, and upload IPAs do
not provide accurate App Store download and installation sizes. A signed App
Thinning Size Report provides a close development estimate, while App Store
Connect reports the final per-device variants after processing. See
[Reducing your app's size](https://developer.apple.com/documentation/xcode/reducing-your-app-s-size)
for Apple's measurement guidance.
