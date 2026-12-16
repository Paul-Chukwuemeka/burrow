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

## Bounded decode-ahead queue evaluation, 2026-12-16

The queue was implemented in `ComicDecodeAhead` and wired into the horizontal
reader so it is the single byte-prefetch and image-warmup scheduler:

- Work is ordered as visible page first, then nearby pages toward the
  direction of travel (inferred from center movement or passed explicitly).
- Page-byte reads and actual image warmups have separate concurrency limits.
  The warmup callback can return a future (`precacheImage`), so a slot stays
  occupied until the decode settles. Byte-cache limits in
  `ComicPageProvider` and the decoded-image pixel budget remain independent.
- Advancing, resetting, or disposing drops queued work and invalidates
  in-flight results. Running work still occupies its real slot until it
  settles because platform image reads and decodes cannot be cancelled.
- Requests deduplicate per page. Failures skip the page and free the slot.
- Horizontal navigation advances the queue and trims page bytes outside its
  window. A page whose metadata resolves after it is built now recomputes its
  decode bounds, preventing an accidental full-resolution 1600 x 2400 decode.
- Defaults after measurement: window 1, 1 concurrent warmup, 2 concurrent
  byte reads; build-time `--dart-define` overrides
  (`BURROW_COMIC_DECODE_WINDOW`, `_WARMUPS`, `_READS`) remain available for
  experiments.

### Method

Same Galaxy S10, Android 12, display override, fixture (100 stored-entry JPEGs,
1600 x 2400, 227 MiB), warm OS cache, horizontal profile build, and benchmark
sequence as above. Each configuration was built with
`--dart-define=BURROW_COMIC_DECODE_READS=2`, installed with `install -r`, and
given one excluded warm-up launch followed by 3 measured runs. The baseline is
3 fresh measured runs of the pre-queue working-tree scheduler (window 3,
unbounded warmups, independent controller prefetch), before queue changes.
Grouped runs were used because reinstalling a 137 MB APK before every run would
add package-install variance; runs were not alternated across configurations.
The phone briefly disconnected during the later zoom quality probe and then
reconnected, so the headroom device run and screenshot check were completed.

### Results (3 measured runs per configuration)

| Configuration | First page ready (median, range) | Cold jump to 90 | Cold jump to 11 | Rapid 20 -> 60 |
| --- | ---: | ---: | ---: | ---: |
| Baseline: w3, unbounded | 651 (420-840) ms | 326 (311-371) ms | 312 (296-366) ms | 374 (344-524) ms |
| w3, 1 warmup | 545 (380-581) ms | 176 (154-185) ms | 170 (167-194) ms | 187 (170-191) ms |
| w3, 2 warmups | 307 (289-340) ms | 186 (182-186) ms | 197 (186-218) ms | 213 (191-258) ms |
| w2, 1 warmup | 404 (290-415) ms | 172 (165-182) ms | 198 (183-298) ms | 202 (197-246) ms |
| w2, 2 warmups | 343 (309-428) ms | 179 (172-182) ms | 189 (177-200) ms | 241 (171-264) ms |
| w1, 1 warmup | 273 (271-382) ms | 188 (163-217) ms | 216 (191-245) ms | 194 (187-270) ms |

Sequential flip ready times (pages 1-10, all targets `prebuilt=true`) had a
median of 28-32 ms across the queue configurations, matching the baseline
median of 29 ms; individual values were 15-83 ms.

| Configuration | Sequential raster p95 (median, range) | Over 16.7 ms | Peak RSS (median, range) | Final TOTAL PSS | Final Graphics |
| --- | ---: | ---: | ---: | ---: | ---: |
| Baseline: w3, unbounded | 13.1 (12.2-20.9) ms | 3 / 69 | 598.7 (592.0-617.4) MiB | 494.2 MiB | 216.8 MiB |
| w3, 1 warmup | 18.7 (13.1-38.0) ms | 6 / 60 | 585.9 (581.3-598.0) MiB | 507.0 MiB | 246.5 MiB |
| w3, 2 warmups | 24.0 (12.7-28.9) ms | 4 / 60 | 604.3 (582.9-611.2) MiB | 519.2 MiB | 252.0 MiB |
| w2, 1 warmup | 21.2 (15.8-31.1) ms | 7 / 60 | 565.3 (554.2-567.3) MiB | 483.7 MiB | 218.6 MiB |
| w2, 2 warmups | 16.8 (15.3-28.9) ms | 6 / 60 | 563.2 (562.0-564.7) MiB | 484.0 MiB | 220.2 MiB |
| w1, 1 warmup | 13.2 (12.3-38.5) ms | 6 / 97 | 540.3 (539.4-540.6) MiB | 423.6 MiB | 168.4 MiB |

Every measured page still decoded at 1365 x 2048 pixels (2.80 MP, about
11.2 MB RGBA). The queue cut cold jumps to about 170-220 ms typical and rapid
jumps to about 190-240 ms, while window 1 reduced final PSS by about 70 MiB,
Graphics by about 48 MiB, and peak RSS by about 58 MiB versus the fresh
baseline. Two concurrent warmups improved first-page time at window 3 in the
grouped runs but did not improve cold or rapid jumps and raised peak memory
and raster tail; the window size was the strongest memory factor. The
alternating warm-cache check below reproduced the startup direction but found
no consistent jump or frame advantage, while one warmup used less memory in
every pair. Window 1 sequential frames were more numerous (31-33 per run
versus 21-26) with similar per-frame p95; this needs validation on real
comics.

Limitations remain: one synthetic stored-entry CBZ with warm OS cache, one
device, profile mode, horizontal mode only, no CBR/compressed archives, no
vertical scrolling, no real scan text, no low-memory device, and only 3
measured runs per configuration after one excluded warm-up. Tail estimates
from 3 samples are weak. The baseline APK was installed earlier, while each
queue configuration had its own install/warm-up.

### Warmup concurrency check with alternating trials, 2026-12-16

The earlier window 3 comparison was grouped, so install and run-order effects
could not be separated from the concurrency change. A second check rebuilt
both variants from the same commit. The only build difference was
`BURROW_COMIC_DECODE_WARMUPS=1` or `=2`; both used window 3, 2 concurrent byte
reads, the same fixture, and the same profile harness.

Protocol and context:

- Device: Samsung Galaxy S10 (SM-G973F, Android 12/API 31, arm64-v8a), ADB
  serial `RF8M91XQSAB`, display override 1080 x 2280 at density 345,
  animation scales 1.5 / 1.0 / 1.5, screen timeout 600000 ms, stay awake on
  while testing.
- Fixture: the same 100-page, 1600 x 2400, stored-entry synthetic CBZ
  (238,105,522 bytes, 227 MiB), copied to app-internal storage before timing.
  Pages decoded at 1365 x 2048. The OS page cache was warm for every measured
  run.
- Six measured trials per configuration, run in six alternating pairs. Pair
  order was: one then two, two then one, one then two, two then one, one then
  two, two then one. One trial was rerun after a shell command timeout; its
  incomplete warm-up launch was discarded. All 12 measured runs completed with
  `BURROW_BENCH done` and no harness errors.
- Before every measured trial the APK was reinstalled, the device was left for
  10 seconds, and one full harness launch was run and excluded. This avoided
  package-replacement overhead and kept first-page timing comparable across
  variants.
- An initial alternating batch that launched immediately after each APK
  replacement was excluded from the comparison: first-page readiness ranged
  from 0.7 to 4.7 seconds in both variants, indicating install or package
  cleanup contention rather than warmup concurrency.

Latency results, median (range across 6 measured runs) in milliseconds:

| Warmups | First page ready | Cold jump to 90 | Cold jump to 11 | Rapid jump 20 -> 60 | Sequential page ready |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 691 (440-1258) | 207 (172-222) | 190 (180-282) | 214 (201-254) | 31.8 (13-49) |
| 2 | 426 (238-1041) | 180 (171-233) | 215 (180-283) | 202 (183-421) | 30.8 (20-69) |

Sequential page ready is the median of each run's median pages 1-10; the
range is the observed per-page spread. Every sequential target reported
`prebuilt=true`.

Frame and memory results, median (range across 6 measured runs). Frame values
are milliseconds; memory values are MiB. Over-budget counts aggregate frames
across all six runs.

| Warmups | Seq build p95 | Seq raster p95 | Seq over 16.7 ms | Rapid raster p95 | Rapid over 16.7 ms | Peak RSS | Final TOTAL PSS | Final Graphics | Final Native Heap |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 9.9 (6.5-12.1) | 23.1 (14.1-52.4) | 14 / 122 | 8.2 (3.4-14.0) | 0 / 36 | 581.6 (576.6-592.6) | 500.6 (487.6-513.2) | 245.2 (244.8-249.8) | 86.7 (83.1-92.0) |
| 2 | 10.3 (7.4-11.9) | 19.6 (13.6-36.2) | 16 / 120 | 9.4 (7.1-20.9) | 2 / 35 | 592.2 (585.5-613.7) | 507.9 (496.6-519.5) | 247.2 (244.9-251.9) | 87.5 (85.2-88.2) |

Paired comparison:

- One warmup used less peak RSS and less final TOTAL PSS in all 6 pairs, less
  Graphics in 4 of 6 pairs, and less Native Heap in 4 of 6 pairs. Median peak
  RSS was 10.5 MiB lower and median PSS was 7.3 MiB lower.
- Two warmups used less first-page time in 4 of 6 pairs, lower cold jump to 90
  in 4 of 6 pairs, and lower rapid jump in 4 of 6 pairs. Cold jump to 11 was
  mixed: one warmup was lower in 3 pairs, two warmups in 2, and 1 pair tied.
  Median differences were 265 ms for first page, 27 ms for cold jump to 90,
  and 12 ms for rapid jump. Cold jump to 11 was 25 ms higher with two warmups.
- Sequential raster p95 was lower with two warmups in 4 of 6 pairs, but total
  over-budget frames were slightly higher (16 / 120 versus 14 / 122). Build
  p95 and rapid over-budget frames were similar. Run ranges overlap heavily.

Chosen default: one concurrent warmup. The production constant
`comicDecodeAheadDefaultMaxWarmups` already equals 1, so no code change was
needed. The decision favors bounded memory and does not claim a latency
winner: jump and frame differences were small, inconsistent across pairs, and
within run-to-run variation, while the memory reduction was consistent. The
trade-off is slower first-page readiness with one warmup by about 265 ms
median. That cost occurs once per book open, while the extra warmup raises
memory throughout the session. Revisit two warmups only if startup becomes a
measured priority on a device with enough memory headroom. Window 1 remains
the production window default from the earlier memory measurements; this
check tested only concurrency at window 3.

Limitations: six runs per configuration on one synthetic stored-entry CBZ,
one device, profile mode, horizontal mode only, and a warm OS cache. APK
replacement and the excluded warm-up launch added setup time not included in
the measured runs. Vertical mode, CBR, compressed archives, real comic scans,
zoom interaction, cold storage, and low-memory devices were not tested. The
sample count is still small for tail estimates, and feedback from installing
the APK may add residual run-to-run variance.

### Decode dimension and zoom quality check

With window 1 and 1 warmup, peak RSS was still about 540 MiB and decoded pages
dominate the remaining graphics memory. A headroom 1.0 variant was built and
measured on the same S10 and fixture (window 1, 1 warmup, 2 reads), with one
excluded warm-up and 3 measured runs. Pages decoded at 1080 x 1620 (1.75 MP,
about 7.0 MB RGBA).

| Configuration | First page ready | Cold jump to 90 | Cold jump to 11 | Rapid 20 -> 60 | Sequential raster p95 | Over 16.7 ms | Peak RSS | Final TOTAL PSS | Final Graphics |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Window 1, headroom 1.5 | 273 (271-382) ms | 188 (163-217) ms | 216 (191-245) ms | 194 (187-270) ms | 13.2 (12.3-38.5) ms | 6 / 97 | 540.3 (539.4-540.6) MiB | 423.6 MiB | 168.4 MiB |
| Window 1, headroom 1.0 | 370 (368-489) ms | 192 (172-208) ms | 162 (144-201) ms | 206 (170-273) ms | 23.3 (10.7-27.0) ms | 7 / 99 | 526.0 (525.5-543.8) MiB | 427.1 MiB | 188.8 MiB |

Peak RSS was only about 14 MiB lower. Final PSS and Graphics were slightly
higher, probably because Flutter's image cache byte budget retained more of
the smaller decoded pages. Cold and rapid jumps and sequential frames did not
improve clearly.

Quality was checked with a generated 1600 x 2400 page containing small body
text, monospace text, thin panel borders, building hatching, speech-bubble
text, and radial line art. At fit size (displayed at 1080 x 1620), the
headroom 1.0 device screenshot looked clear and close to the 1.5 case; an
offline pixel comparison gave an edge-energy ratio of 0.97 for text and
hatching. At 2x zoom, the headroom 1.0 device screenshot was visibly softer on
text and fine radial/hatching lines. The offline comparison gave an
edge-energy ratio of 0.67 for text and 0.55 for hatching at 2x zoom.

Recommendation: keep headroom 1.5 and the 2048 px cap. Reducing decode size
did not deliver a useful memory reduction at the process level and visibly
softened zoomed text and line art. If low-RAM devices need a smaller footprint,
first bound decoded-image retention (the image cache appears to keep more
pages than the active window), or offer a separate quality setting scoped to
those devices.

### Next steps

1. Bound decoded-image retention, not just decode requests. Graphics memory
   still holds many previously viewed pages after jumps. Test evicting or
   lowering the lifetime of image-cache entries outside the active window and
   re-measure PSS/Graphics.
2. Validate window 1 and the queue on real mixed-size CBZ comics, including
   rapid flips and text/art at fit and zoom, before making it the final
   default on all devices.
3. Add vertical mode to the bounded queue with viewport-based decode bounds;
   vertical pages still use independent prefetch and unbounded natural decode.
4. Measure CBR extraction cost and solid-archive behavior before reusing this
   queue for CBR. CBR currently holds every page in Dart memory.
5. Re-run this benchmark with real fixtures, compressed archives, cold
   storage, and at least one memory-constrained device; 3 samples per
   configuration are only directional.

The isolated `.benchmark` package, its external fixture directory, and
temporary benchmark files on the phone were removed after these runs. The
normal `com.paulchukwuemeka.burrow` install was not updated or uninstalled.
