# Comic archive I/O microbenchmark

Run `cargo run --offline --release --example comic_io_benchmark -- /path/to/book.cbz`
from `rust/`. The program takes 30 samples of opening the archive, reading its
first page, and reading a page at 90% of its length. These are individual Rust
archive operations, not time to display a page. Later samples generally use
the operating system's warm file cache. For process peak RSS on Linux, run the
built example with `/usr/bin/time -f '%M KiB'`.

## Host observation, 2026-12-15

On Linux x86-64, Intel Core i7-8665U, an optimized build read a generated
227 MiB CBZ containing 100 stored JPEG entries, each 1600 × 2400 pixels.
The generated pages contain noise and simple shapes and are not representative
of every comic. A second warm-cache run yielded:

| Operation | Median | p95 |
| --- | ---: | ---: |
| Open and index archive | 1.26 ms | 2.03 ms |
| Read first page | 2.97 ms | 5.95 ms |
| Read page at 90% | 2.86 ms | 4.03 ms |

The standalone process peaked at 4,784 KiB RSS; that excludes Flutter, decoded
images, GPU resources, and the operating system file cache. These numbers do
not measure the decode-ahead change, image decoding, frame times, Android, cold
storage, or end-to-end latency. They are not a before/after comparison. A
profile-mode run on a current Android build with representative files is still
needed for those questions.

## Android phone observation, 2026-12-16

On a Samsung Galaxy S10 (SM-G973F, Android 12), the same Rust example was
cross-compiled for arm64 and run through ADB against a generated 227 MiB,
100-page CBZ (1600 × 2400 JPEGs, stored ZIP entries). Thirty mostly warm-cache
samples gave:

| Operation | Median | p95 |
| --- | ---: | ---: |
| Open and index archive | 0.32 ms | 0.65 ms |
| Read first page | 2.20 ms | 3.02 ms |
| Read page at 90% | 1.95 ms | 3.21 ms |

The standalone process peaked at 5,668 KiB RSS. This measurement excludes
the reader UI, the bridge, image decoding and GPU memory; it does not measure
page-turn latency or the decode-ahead scheduling change. The synthetic pages
and warm cache also limit how much this predicts cold or real-world use.

## Full-reader profile benchmark on Android, 2026-12-16

Device and build:

- Samsung Galaxy S10, SM-G973F, Android 12 (API 31), arm64-v8a. ADB serial
  `RF8M91XQSAB`.
- Display override 1080 x 2280 at density 345 (about 501 x 1057 logical dp,
  device pixel ratio 2.16). Window animation scale 1.5, transition 1.0,
  animator 1.5.
- Isolated profile-mode APK with application ID
  `com.paulchukwuemeka.burrow.benchmark`, built from
  `tool/comic_device_benchmark.dart` with `BURROW_BENCHMARK=1`. The normal
  `com.paulchukwuemeka.burrow` install was left untouched.
- Fixture: the same 100-page, 227 MiB (238,105,522 bytes) synthetic CBZ with
  1600 x 2400 stored JPEG entries. The harness copied it from external app
  storage into app-internal storage before timing, matching where imported
  books live. The first run's 11.1 s copy is excluded from all timings.

Method:

- Profile build, horizontal comic reader, in-memory library database.
- `first_page_ms` runs from just before `runApp` to the first post-frame
  callback with page 0 on screen and its image resolved. It excludes process
  startup before Dart `main`, `RustLib.init` (2-3 ms), and fixture staging.
  Separate `am start -W` cold-launch `TotalTime` ranged 775-2976 ms across
  runs (2976 ms on the first launch after APK install).
- `ready_ms` runs from `jumpToPage` until a new frame has been built and the
  target page with a resolved image is inside the screen bounds. This rejects
  off-screen pages that `PageView` prebuilds as neighbors; polling is 5 ms.
  Frame timings come from `addTimingsCallback`; memory samples come from
  `ProcessInfo.currentRss` (50 ms timer) plus `dumpsys meminfo` at the end.
- Each run force-stops the app first. Ranges below are across repeated runs
  (current: 3 runs; prior scheduler: 2 runs) on a warm OS file cache.
- Sequence: open page 0, settle 2 s, flip pages 1-10 (350 ms dwell each),
  jump to 90, jump back to 11, then jump 20 -> 60 after 10 ms (rapid jump).
- Controlled comparison swapped only `lib/services/comic_decode_ahead.dart`
  to its `HEAD` version (prior scheduling), rebuilt, ran, then restored the
  working-tree version byte-for-byte. Everything else was identical.

Results (current working-tree scheduler):

| Measurement | Across runs |
| --- | --- |
| First page ready | 314, 401, 774 ms (774 ms was the first run after APK install) |
| Sequential flip ready (pages 1-10, prebuilt neighbor) | 14-39 ms per page |
| Cold jump to 90 | 341, 358, 558 ms |
| Cold jump to 11 | 298, 312, 652 ms |
| Rapid jump 20 -> 60 | 349, 350, 665 ms |
| Sequential frames | 22-25 frames, build p95 7.5-9.9 ms, raster p95 12.5-14.2 ms, 0-1 over 16.7 ms |
| Peak process RSS | 587-596 MiB |
| Final `dumpsys meminfo` | TOTAL PSS 477-503 MiB, Graphics 206-216 MiB, Native Heap 99-118 MiB |

Every page decoded at 1365 x 2048 pixels (2.80 MP, about 11.2 MB RGBA). The
2048 px dimension cap binds. Decode-ahead and `PageView` neighbor prebuilding
explain the sequential flips: all sequential targets were already decoded
before the jump (`prebuilt=true`).

Controlled comparison with the prior scheduling:

| Measurement | Prior scheduler | Current scheduler |
| --- | --- | --- |
| First page ready | 374, 426 ms | 314, 401, 774 ms |
| Sequential flip ready (prebuilt) | 16-39 ms | 14-39 ms |
| Cold jump to 90 | 350, 366 ms | 341, 358, 558 ms |
| Cold jump to 11 | 300, 302 ms | 298, 312, 652 ms |
| Rapid jump 20 -> 60 | 684, 706 ms | 349, 350, 665 ms |
| Sequential frames over 16.7 ms | 7/29, 4/21 (19-24%) | 0/25, 1/24, 1/22 (0-4.5%) |
| Sequential raster p95 | 26.5, 34.4 ms | 12.5, 14.2, 12.8 ms |
| Peak process RSS | 676, 817 MiB | 587-596 MiB |
| Final TOTAL PSS | 512-645 MiB | 477-503 MiB |
| Final Graphics memory | 227-362 MiB | 206-216 MiB |

The scheduling change's measurable device benefit is on rapid jumps, stale
work, raster jank and memory, not on an isolated cold jump. Isolated cold
jumps are about the same (roughly 300-360 ms typical) because the cost is
waiting for one on-demand image decode; the Rust byte read was only about
2 ms in the microbenchmark. First-page readiness also shows no scheduler
effect, which is expected because both versions request page 0 first at the
center 0 window. One current run right after install was slower across the
board; later runs were stable, so treat the 558/652/665 ms values as outlier
spread rather than a scheduling regression.

Limitations: one synthetic stored-entry CBZ on one warm-cache device; no
CBR, compressed archives, cold storage, real scanned comics, vertical mode,
zoom interaction, or low-memory device; profile mode rather than release;
only one long jump distance (pages 10 to 90). `ready_ms` stops at the built
frame, while raster cost is captured separately by `FrameTiming`. The
`dumpsys meminfo` PSS reading is taken after the whole sequence, and process
total RSS includes all isolates and GPU resources.

## Next optimization from this evidence

Test a bounded decode-ahead concurrency and a smaller window before changing
I/O. Byte reads are only about 2 ms; cold jumps wait roughly 300-350 ms for
the target image decode, while `advance` starts up to seven full-resolution
decodes at once (window 3 on each side). A queue of 1-2 concurrent decodes,
visible page first and then nearest neighbors along the travel direction, is
the next experiment to test whether contention is adding to that decode wait
and to bring down the ~590 MiB peak. In parallel, evaluate lowering the
2048 px decode cap or the 1.5 zoom headroom: 11.2 MB per decoded page leaves
206-216 MiB in graphics memory after a short session, which is risky on
lower-RAM phones. Re-run this harness after each change; do not infer
full-reader gains from the Rust-only archive microbenchmark.

To reproduce: build with
`BURROW_BENCHMARK=1 flutter build apk --profile --target-platform android-arm64 -t tool/comic_device_benchmark.dart`,
install `build/app/outputs/flutter-apk/app-profile.apk`, place the fixture at
`/sdcard/Android/data/com.paulchukwuemeka.burrow.benchmark/files/benchmark.cbz`,
launch the `.benchmark` package, and read `BURROW_BENCH` lines from `adb logcat`.
