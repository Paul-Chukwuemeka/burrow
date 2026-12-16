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

## Head-to-head against CDisplayEx on the same phone, 2026-12-16

This test compared Burrow with CDisplayEx on the same Galaxy S10, Android 12
(SM-G973F, ADB serial `RF8M91XQSAB`, display override 1080 x 2280 at density
345, animation scales 1.5 / 1.0 / 1.5). Burrow was the profile build of the
working tree at `com.paulchukwuemeka.burrow.benchmark` with the touch-mode
launcher from `tool/comic_device_benchmark.dart` (`BURROW_BENCH_TOUCH=true`).
CDisplayEx was the installed full edition 1.3.96 (6296) with its defaults
left unchanged. Both apps used horizontal single-page mode, fit width, and
the same 120 ms held touch injections. CDisplayEx page taps advance on the
right side and open controls on the center; its bottom slider was used for
jumps. Burrow used its own right-side page tap, center chrome tap, and bottom
slider. The phone stayed unlocked on AC power; pointer location and touch
location overlays were recorded, then all device settings and benchmark
artifacts were restored or removed afterwards.

Fixture: a deterministic synthetic CBZ with 100 stored JPEG pages,
1600 x 2400 pixels each, 237,763,076 bytes (226.8 MiB), SHA-256
`53a4c8cd17c51a5313bf28587cb06eda11d1651791dfdea1210f880a4f103939`,
median JPEG size 2,376,501 bytes. Pages contain flat colour panels, circles,
and simple shapes, not scanned comic art. Burrow staged the file into its
app-internal documents directory before the timed section, matching the
automatic harness above. CDisplayEx opened its shared-storage copy under
`/sdcard/Download/burrow-bench/`. Both files were warm in the OS cache.

Method:

- Each trial force-stopped both apps, then launched the app under test fresh
  and left it on its entry screen: Burrow's single-item benchmark launcher,
  or CDisplayEx's Reading list with the benchmark item as the first row.
  The timed section began later with a 2.5 s screen-recorder pre-roll, so
  app process startup, Rust/Dart init, indexing, and fixture staging are not
  included. The "open" measurement covers tapping the list/launcher entry
  through the first visible page in the already-running app.
- Choreography per trial: open the book; wait 2.5 s; tap next page five times
  (pages 1 to 6) with 2.2 s between taps; tap center to show controls; wait
  1.2 s; tap the slider at page 90; wait 2.5 s; tap the slider at page 11;
  wait 2.5 s; tap the slider at page 20 and then at page 60 as soon as the
  first touch command finished; wait 3 s. CDisplayEx then reset the slider to
  page 1, pressed Back to save that position, and was force-stopped. Burrow
  opens at page 1 after a force-stop. After all runs, CDisplayEx showed
  "1 page read of 100" for the benchmark item, and its other library items
  were untouched.
- One excluded warm-up per app ran first. Then four measured trials per app
  ran in alternating order, B1 C1 B2 C2 B3 C3 B4 C4, using the same script and
  fixture. Earlier aborted recording attempts were caused by the shell
  wrapper and screen recorder not finalizing the MP4; those attempts had no
  valid recording and were rerun before measurement. No completed trial was
  discarded.
- Touch timing: each tap used `input motionevent DOWN x y`, slept 120 ms,
  then `input motionevent UP x y`. Screen recording ran at 4 Mbit/s with
  Android's pointer overlay visible. Press start was the first recorded frame
  where the `Prs` overlay field showed the pressed red state. A page was
  counted as visible at the first frame whose page-body region (left 850 px
  of the 386-1900 px page area, leaving out chrome and slider) matched that
  app's reference screenshot for the target page within a mean absolute
  difference of 12/255 and stayed matched for three consecutive frames.
  Reference screenshots were captured in the same app, layout, and page
  position. Settled pages matched at 2.2-8.7 MAD; transition frames exceeded
  the threshold. Video timestamps give roughly 17 ms frame resolution, with
  screenrecord variable-frame-rate capture.
- Memory: `VmHWM` (kernel peak RSS) and `VmRSS` came from
  `/proc/<pid>/status` at the end of the trial, while a background sampler
  polled `VmRSS` every ~0.15 s. `dumpsys meminfo` at the end of the trial
  supplied TOTAL PSS, TOTAL RSS, and Graphics. `/proc/<pid>/smaps_rollup` was
  permission-denied for the shell user, so in-trial peak PSS could not be
  read.

### Observed latency

Milliseconds, median (range across 4 measured trials) unless noted. Each
sequential-turn row pools 5 taps per trial (20 samples per app).

| User action | Burrow | CDisplayEx | Paired median B - C |
| --- | ---: | ---: | ---: |
| Open book from entry screen to page 1 | 759 (601-1050) | 668 (664-684) | +83 ms (CD faster in 3 of 4 pairs; range -68 to +386) |
| Sequential page turn (five next-page taps) | 704 (684-768) | 769 (752-802) | -67 ms (Burrow faster in all 4 pairs, by 54-69; per-trial medians) |
| Long jump to page 90 via slider | 768 (636-837) | 431 (396-482) | +337 ms (CD faster in all 4 pairs, +235 to +407) |
| Backward jump to page 11 via slider | 816 (675-970) | 399 (365-432) | +426 ms (CD faster in all 4 pairs, +293 to +538) |
| Rapid retarget: first touch to page 60 visible | 992 (905-1002) | 652 (632-718) | +306 ms (CD faster in all 4 pairs, +255 to +370) |
| Rapid retarget: second touch to page 60 visible | 719 (656-739) | 402 (382-452) | +298 ms (CD faster in all 4 pairs, +241 to +357) |

One excluded warm-up trial per app gave: Burrow open 733, turns
681-698, jumps 698-771, rapid first-to-final 902 and second touch to page 60
647 ms; CDisplayEx open 665, turns 784-786, jumps 366-464, rapid first-to-final
668 and second touch to page 60 413 ms. In the rapid sequence, neither app settled on the intermediate
page 20 before page 60 appeared; the minimum MAD to page 20 was 41.4 for
Burrow and 42.2 for CDisplayEx. The scripted down-to-down gap between the two
rapid touches was similar for both apps (median 261 ms Burrow, 257 ms
CDisplayEx, because each touch holds for 120 ms plus input command time).

Observed user-facing pattern: Burrow was consistently about 50-70 ms faster
on ordinary next-page taps and similar on opening the book, while CDisplayEx
was consistently faster on slider jumps and rapid retargeting by about
300-430 ms. Burrow's jump times were close to its page-turn times; CDisplayEx's
slider jumps were faster than its own page-turn time under these settings.
The cause of that difference (transition style, rendering path, or caching)
was not instrumented here. These numbers include each app's own transition
animation and touch response as captured on screen.

### Observed memory

MiB, median (range across 4 measured trials). VmHWM and sampled VmRSS are
process totals from `/proc`; PSS, RSS, and Graphics are the final
`dumpsys meminfo` readings after the last action. Paired differences show
Burrow minus CDisplayEx.

| Measure | Burrow | CDisplayEx | Paired median difference |
| --- | ---: | ---: | ---: |
| Peak process RSS (`VmHWM`) | 744.5 (733.2-778.7) | 307.3 (306.6-309.1) | +437.3 MiB |
| Peak sampled `VmRSS` (~0.15 s polling) | 734.4 (730.1-746.7) | 307.2 (306.6-308.9) | not paired |
| Final TOTAL PSS | 581.6 (573.7-616.6) | 159.0 (148.7-165.0) | +424.5 MiB (range +421.2 to +451.6) |
| Final TOTAL RSS | 663.3 (657.0-695.4) | 298.3 (297.7-299.5) | not paired |
| Final Graphics | 300.0 (296.5-311.9) | 28.8 (28.3-29.6) | +270.9 MiB (range +268.2 to +282.8) |

Burrow's higher memory is dominated by Graphics memory, consistent with
Flutter rendering and retained decoded page images; CDisplayEx showed about
29 MiB Graphics. The measurement is limited to end-of-trial dumpsys for PSS
and the kernel high-water RSS mark; it does not show peak PSS within a trial.
The memory readings include all stages of the choreography (open, page turns,
and jumps) and differ from the automatic harness above, which stages the file
to internal storage and reads `ProcessInfo.currentRss`.

### Limits and recommendation

Not tested: cold app startup from launcher (both apps were already running
before the timed tap), cold storage or network storage, real scanned comics
with mixed page sizes and compressible content, CBR and compressed archives,
vertical/continuous reading mode, zoom and pan, night or low-memory states,
other devices, and release-mode Burrow. Burrow's profile build may carry
debug overhead compared with a release build, while CDisplayEx was an
installed release-style app; the launcher screen is also simpler than
CDisplayEx's Reading list, so the open metric is not a matched UI comparison.
Frame timing and jank were not compared because the apps use different
rendering stacks and equivalent per-frame instrumentation was not available;
the screen-recorded action latencies are the comparable user-facing result.
One synthetic fixture and four measured trials per app keep tail estimates
weak.

Recommendation: keep sequential page-turn behavior, which is consistently a
little faster than CDisplayEx, but treat memory and long jumps as the gaps
worth closing. Burrow's roughly 745 MiB peak RSS, 582 MiB final PSS, and
300 MiB Graphics on a 100-page synthetic comic are high for mid-range phones,
so decoded-image retention and graphics-memory work should continue before
claiming an overall win. Re-run this head-to-head on real scanned comics,
vertical mode, cold startup, and at least one memory-constrained phone, and
include release-mode Burrow, before using these figures as a final product
claim. The benchmark fixture, recordings, scripts, isolated package, and
device overlays were cleaned up or restored after the runs; normal Burrow and
CDisplayEx user data were left intact.

## Comic reader memory and jump optimization, 2026-12-16

This pass targeted two gaps from the head-to-head above: retained decoded
images and long-jump latency. It used the same Galaxy S10 (SM-G973F,
Android 12, serial `RF8M91XQSAB`, display override 1080 x 2280 at density 345,
warm cache, horizontal single-page reading, synthetic 100-page CBZ fixture)
and the same screen-recorded touch choreography and visible-page endpoint.

### Investigation

Temporary instrumentation in the benchmark build read Flutter `ImageCache`
counts, live page widget indices, `ProcessInfo.currentRss`, `/proc` memory,
and staged `dumpsys meminfo` output during the normal touch sequence.

Before the fix:

- `ImageCache.currentSize` grew with reading and ended at 9 decoded pages,
  about 96 MiB of tracked decoded images, even though only 3 page widgets
  and 3 live image entries stayed in the tree. Pages removed from the
  decode-ahead window were never evicted from the image cache.
- The pager built intermediate pages during long slider jumps because
  `PageController.animateToPage` animated across the whole book. The touch
  trace showed pages such as 82-85, 27-30, and 45-48 being built during
  jumps, starting extra loads and decodes along the way.
- The decode-ahead window was only recentered from `onPageChanged`, after the
  jump animation was already under way, so the target page was not prioritized
  at touch time.
- Sequence diagnostics showed Graphics rising from about 158 MiB after page
  turns to 297 MiB after the first long jump, with final PSS about 522 MiB.
  A single-page diagnostic run ended at about 92 MiB Graphics with 2 live
  pages, confirming that live decoded pages and GPU allocations, not the
  Rust archive reader, dominate this metric.

### Changes made

- `ComicReaderController.jumpToPage` now slides only to a neighbour page.
  Jumps of more than one page use `PageController.jumpToPage`, so the pager
  does not build every page along the scroll path. Neighbour flips and
  neighbour slider moves still animate.
- Horizontal flip and jump targets are reported to the reader synchronously
  before navigation, so the decode-ahead queue drops stale work and starts the
  target window immediately.
- `ComicDecodeAhead` accepts an `onEvict` callback and reports providers for
  pages leaving its window, on reset, and on disposal. The reader evicts those
  entries from Flutter's image cache. The page-byte cache stays separate and
  unchanged.
- Lazy comic page widgets evict their active image provider when the widget is
  disposed or its page or bounds change, and use a load generation counter so
  a late byte load cannot update the wrong page. Vertical lazy pages benefit
  from the same disposal cleanup.
- Decode bounds, zoom headroom (1.5), 2048 px cap, 4 MP pixel cap, page order,
  and resume handling were not changed. No resolution or zoom-quality trade-off
  was made.

After the fix, the instrumented cache stayed at 3 decoded pages, about
32 MiB, through page turns and all jumps, with no intermediate pages built
during long jumps. Stage diagnostics after page turns fell from about 158 MiB
to 117 MiB Graphics, after the first long jump from 297 MiB to 207 MiB, and
at the tail from about 522 MiB to 430 MiB PSS. The remaining Graphics high-water
is still much higher than the size of three decoded images; Flutter/Impeller
and the Android graphics driver retain additional allocation, so graphics
memory is not yet equivalent to the active-page count.

### Baseline and improved measurements

Two phases ran on the same device and fixture with the same scripts:

- Baseline: the pre-change touch build of the isolated `.benchmark` package.
- Improved: the same package rebuilt with the changes above.
- Each phase ran one excluded warm-up per app, then four measured trials per
  app in alternating order `B1 C1 B2 C2 B3 C3 B4 C4`.
- The baseline phase ran 19:09-19:17 and the improved phase ran 19:37-19:44
  on the same day. No completed measured trial was dropped. The baseline
  sample included one slow rapid retarget (1679 ms) and one slow backward jump
  (1086 ms); both remain in the tables and medians.
- Timing is touch-down (red `Prs` overlay frame) to the first frame matching
  the target reference page in the page-body region with MAD below 12/255 and
  staying matched for three frames. All timings are screen-recorded action
  latencies, not Burrow internal frame timestamps. Frame jank was not compared
  because an equivalent Android-level method for both apps was not available.
- Memory methods match the previous head-to-head: `VmHWM` and `VmRSS` from
  `/proc/<pid>/status`, a ~0.15 s `VmRSS` sampler, and end-of-trial
  `dumpsys meminfo` for TOTAL PSS, TOTAL RSS, and Graphics. Peak PSS sampling
  remained unavailable because shell access to `/proc/<pid>/smaps_rollup` is
  denied.

Burrow baseline versus improved, milliseconds, median (range across 4 trials).
"Rapid first" runs from the first rapid touch to page 60 visible; "rapid
second" runs from the second rapid touch to page 60 visible. Sequential turns
pool 20 taps per app per phase.

| Burrow measure | Baseline | Improved | Paired median change |
| --- | ---: | ---: | ---: |
| Open book to page 1 | 708 (562-835) | 866 (780-1256) | +236 ms; not improved, higher in this run |
| Sequential page turn | 702 (684-735) | 701 (681-803) | -2 ms; unchanged |
| Jump to page 90 | 775 (622-788) | 467 (432-484) | -308 ms (range -356 to -138) |
| Backward jump to page 11 | 813 (668-1086) | 476 (417-536) | -396 ms (range -553 to -131) |
| Rapid retarget, first touch to page 60 | 945 (903-1928) | 659 (633-687) | -295 ms (range -1241 to -252) |
| Rapid retarget, second touch to page 60 | 691 (652-1679) | 393 (368-403) | -308 ms (range -1276 to -264) |

Memory, MiB, median (range across 4 trials). Negative change means Burrow used
less memory after the fix.

| Burrow memory measure | Baseline | Improved | Paired median change |
| --- | ---: | ---: | ---: |
| Peak process RSS (`VmHWM`) | 706.3 (684.5-729.2) | 569.7 (554.4-587.6) | -138.5 MiB (range -163.3 to -104.6) |
| Final TOTAL PSS | 539.0 (504.1-572.6) | 427.6 (414.7-455.7) | -109.9 MiB (range -157.9 to -51.5) |
| Final TOTAL RSS | 624.6 (587.9-658.2) | 519.8 (507.5-544.1) | -102.5 MiB (range -150.3 to -48.8) |
| Final Graphics | 294.4 (245.3-297.4) | 204.9 (198.6-221.7) | -89.5 MiB (range -98.8 to -23.6) |

### Improved Burrow against CDisplayEx

CDisplayEx was re-run in the same two phases under the same scripts. Its
results were stable across the two phases; the improved-phase medians are
shown here. Burrow is still the profile build, while CDisplayEx is the
installed full 1.3.96 (6296) release-style app. A matched release-mode Burrow
run was not done, so build-type overhead remains a limitation.

Milliseconds, median (range across 4 trials), improved phase:

| Measure | Burrow improved | CDisplayEx | Paired median B - C |
| --- | ---: | ---: | ---: |
| Open book to page 1 | 866 (780-1256) | 658 (649-684) | +191 ms (CD faster in all 4 pairs) |
| Sequential page turn | 701 (681-803) | 769 (766-800) | -70 ms (Burrow faster in all 4 pairs) |
| Jump to page 90 | 467 (432-484) | 389 (366-431) | +60 ms (CD faster in all 4 pairs) |
| Backward jump to page 11 | 476 (417-536) | 400 (362-449) | +70 ms (CD faster in 3 of 4 pairs; one pair -17 ms) |
| Rapid retarget, first touch to page 60 | 659 (633-687) | 734 (636-751) | -85 ms (Burrow faster in 3 of 4 pairs) |
| Rapid retarget, second touch to page 60 | 393 (368-403) | 452 (385-469) | -68 ms (Burrow faster in 3 of 4 pairs) |

Memory, MiB, median (range across 4 trials), improved phase:

| Measure | Burrow improved | CDisplayEx | Paired median B - C |
| --- | ---: | ---: | ---: |
| Peak process RSS (`VmHWM`) | 569.7 (554.4-587.6) | 301.6 (299.5-302.8) | +267.6 MiB |
| Final TOTAL PSS | 427.6 (414.7-455.7) | 139.1 (138.1-146.6) | +289.1 MiB |
| Final TOTAL RSS | 519.8 (507.5-544.1) | 293.8 (291.4-294.0) | +227.1 MiB |
| Final Graphics | 204.9 (198.6-221.7) | 28.7 (28.6-29.4) | +175.8 MiB |

The largest Burrow gains are long jumps and rapid retargeting: jump medians
are now about 60-70 ms behind CDisplayEx instead of about 300-400 ms behind,
and rapid second-touch response is slightly faster than CDisplayEx in this
sample. Sequential turns remain about 70 ms faster. Opening the book was
slower for Burrow in this run and remains a gap. Memory dropped by roughly
20-30% across peak RSS, PSS, and Graphics, but Burrow is still about 2.7x
CDisplayEx on peak RSS/PSS and about 7x on Graphics. The remaining memory gap
is mainly Graphics and native/Flutter allocations, not compressed page bytes.

### Limits and conclusion

- One synthetic warm-cache CBZ on one phone in horizontal single-page mode;
  real scanned comics, CBR/compressed archives, vertical reading, cold storage,
  low-memory conditions, and zoom quality were not re-benchmarked in this pass.
  Decode resolution and zoom headroom were left unchanged, so this change did
  not trade away zoom detail.
- Profile-mode Burrow against release-style CDisplayEx. The absolute memory
  and timing values are not matched release-mode results.
- Four measured trials per app per phase, with baseline outliers retained.
  Tail estimates remain weak, and the higher open latency in the improved
  phase was not isolated to a specific cause.
- No equivalent frame-jank comparison was added; all interaction numbers are
  screen-recorded touch-to-visible-page latencies.
- New unit tests cover decode-ahead eviction on window moves, reset and
  disposal, stale loads without providers, and controller target prioritization
  with immediate long jumps. Targeted decode-ahead, controller, and new tests
  pass, and Flutter analysis reported no issues for the changed files. The
  existing preview-strip widget test still fails in this working tree because
  its thumbnail pages load asynchronously without test-time async pumping.

Recommendation: keep these changes. They remove the unbounded decoded-image
cache growth and long-animation page flood, cut long-jump and rapid-retarget
latency by 40-50%, and reduce Burrow memory by roughly 100-150 MiB without
changing page resolution or sequential turn speed. Continue work on retained
GPU/Flutter graphics memory and on opening latency, and validate with a
release-mode build, real scanned comics, vertical mode, and a low-memory
phone before calling Burrow equal to or better than CDisplayEx overall.

The isolated `.benchmark` package, fixture copies, recordings, scripts, and
device settings used for this pass were removed or restored afterwards. The
normal Burrow and CDisplayEx installs, personal comic files, and reading
progress were left intact; the CDisplayEx benchmark item showed page 1 before
its temporary fixture copy was deleted.
