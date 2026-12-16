# CBZ and CBR reader performance plan

## Goal

Open comics quickly and keep page turns smooth without holding the entire comic in memory. Preserve page order, reading position, covers, reading modes, and useful errors. Measure improvements on actual devices before choosing final performance targets.

## Current behavior

- CBZ: `ComicPageProvider.open` reads the entire archive into Dart memory and accesses every image to obtain dimensions before showing the saved page. The provider caches seven additional page-byte arrays; its per-page lookup scans archive entries.
- CBR: Rust extracts all image members, assembles page DTOs, and passes their bytes to Dart before displaying the reader. Library metadata currently defers its cover.
- Horizontal mode bounds decoded image dimensions and warms nearby pages. Vertical mode does not use the same decode bounds. Prefetching and decode-ahead are separate mechanisms.
- Rust already has a file-backed ZIP reader and entry-level reads. Its existing comic parse API still returns every page, so it needs a separate reader-oriented API.
- The checked-in CBR fixture is synthetic; existing tests document a gap for externally produced RAR archives.

These are implementation observations, not benchmark results. `archive` decoder behavior and the cost of reading image content should be verified against the locked dependency, rather than inferred from comments alone.

Progress: the reader now has a file-backed CBZ source with on-demand page reads, request deduplication, and a bounded byte cache. Device benchmarks, CBR changes, and coordinated prefetch remain outstanding. Unknown page dimensions are filled as pages are read; vertical layout and large-file behavior still need device validation.

Update 2026-12-16: a first full-reader profile benchmark on the Galaxy S10 is recorded in `docs/comic-io-benchmark.md`. It covers one synthetic 100-page CBZ in horizontal mode. The visible-first scheduling change measured better rapid-jump latency, raster jank, and memory than the prior schedule, but isolated cold page jumps still take ~300-350 ms and peak process RSS is ~590 MiB. The next experiment is a bounded decode-ahead queue with a smaller window; vertical mode, CBR, real books, and low-memory devices still need measurement.

Update 2026-12-16 (queue evaluation): the bounded queue is implemented for horizontal mode with separate byte-read and actual-warmup limits, stale-work invalidation, deduplication, failures, reset/disposal, and default window 1 / 1 warmup / 2 byte reads. On the same S10 and synthetic fixture, 3 measured runs per configuration put cold jumps at about 170-220 ms and rapid jumps at about 190-240 ms; window 1 lowered final PSS to about 424 MiB, Graphics to about 168 MiB, and peak RSS to about 540 MiB. Two concurrent warmups did not improve cold/rapid jumps and raised memory/raster tail. A later alternating warm-cache check at window 3 used six measured runs per variant in six balanced pairs: one warmup had lower peak RSS and final PSS in every pair, while two warmups lowered median first-page readiness by about 265 ms but did not consistently improve jumps or frame timing. One warmup remains the default. Headroom 1.0 was measured on the same device (1080 x 1620 per page): peak RSS fell only about 14 MiB, final PSS and Graphics were slightly higher, and fit-size text was clear while 2x-zoomed text and fine lines were visibly softer. It was not adopted; keep headroom 1.5 and the 2048 px cap. Next: bound decoded-image retention outside the active window, integrate vertical mode, validate on real CBZ and zoom, and measure CBR extraction cost. The phone `.benchmark` package, fixture, and temporary files were removed; the main app retained its previous install timestamps and data directory.

## 1. Establish baseline and fixtures

- Add a repeatable profile-mode benchmark procedure and record device, OS, build, archive size, page count, image dimensions, compression method, and whether filesystem caches are warm.
- Measure open-to-first-visible-page, resume-to-visible-page near the end, page-turn latency, frame timing, peak process memory, and retained memory after closing. Include vertical scrolling, fast page turns, and large jumps.
- Use small and large CBZs, mixed-size pages, and externally produced CBRs covering supported RAR versions, compressed members, and solid archives. Document fixture provenance and redistribution rights; keep large private fixtures outside the repository if needed.
- Record baseline distributions across repeated runs, including at least one memory-constrained Android device. Set numerical acceptance targets after seeing the baseline; keep correctness and memory boundedness as hard requirements.

**Done when:** benchmark instructions and results can be reproduced, and the team knows which devices and archives expose the worst delays and memory peaks.

## 2. Introduce a shared page-source lifecycle

- Extend the existing `ComicPageSource` abstraction to support asynchronous open, page metadata, on-demand byte reads, and explicit close/dispose. Represent unknown dimensions so pages can display before all dimensions are known.
- Define stable page identifiers by archive entry index, rather than filename alone, to handle duplicate names deterministically. Preserve established natural ordering and add an explicit tie-breaker.
- Define cancellation and ownership for opening, page requests, book switches, and disposal; deduplicate concurrent reads of the same page. Prevent late results from updating a closed reader.
- Keep the current reader behavior available during migration and make the new source usable by both reader modes and the preview strip.

**Done when:** source contract tests cover concurrent requests, ordering, failures, disposal during work, and reopening another book without stale results.

## 3. Implement file-backed CBZ loading

- Add a Rust/FFI comic handle that opens a ZIP, validates and indexes its central directory, returns ordered entry metadata, reads an individual entry, and closes resources. Investigate reusing the existing `EpubArchive` safely; it currently addresses entries by name, which requires care with duplicates.
- Keep archive parsing and decompression away from the UI isolate. Open the saved page first; resolve image dimensions when its bytes are available. Fetch other dimensions incrementally where vertical layout needs them, with stable placeholders and position handling.
- Enforce compressed and declared decompressed size limits before allocation and actual per-entry read limits during extraction. Explicitly handle invalid size metadata, encrypted entries, unsupported compression, and corrupt pages.
- Replace the CBZ reader path with the new source and a byte-budgeted cache. Keep enough stable byte identity for Flutter image-cache reuse, without retaining the archive contents or creating avoidable copies.
- Ensure a missing library cover is derived from the first page, even when the reader resumes elsewhere.

**Done when:** first page appears without reading all page contents; large CBZ memory does not grow with total image payload; page order, resume, covers, and errors match the intended behavior; benchmarks show the effect.

## 4. Implement CBR loading using measured backend capabilities

- Prototype `rars` listing and member reads on real archives, including solid and non-solid files. Measure whether each read repeats decompression or requires prior members, and validate supported versions and error behavior.
- Implement the shared source using on-demand reads where efficient. For solid archives, evaluate bounded sequential extraction into a size-limited temporary disk cache; do not assume random access is cheap. Define cleanup on close, failures, startup, and storage pressure.
- Avoid passing all page bytes through one FFI result. Bound extraction, memory, and temporary disk use; preserve the current size protections and report unsupported or corrupt archives clearly.
- Investigate extracting the first-page cover during library scanning without making bulk scans unacceptably slow. If costly, retain deferred extraction and backfill it on open.

**Done when:** representative real CBRs open and navigate correctly, memory stays bounded, solid-archive tradeoffs are documented, and first-page and resume benchmarks are recorded.

## 5. Coordinate prefetch, decode, and vertical rendering

- Replace independent byte-prefetch and decode-ahead scheduling with a bounded queue: visible page first, then nearby pages biased toward travel direction. Deduplicate work, limit concurrent I/O and decodes, and invalidate stale queued work after a jump, book change, or close. **Partially done (horizontal):** bounded queue, separate read/warmup limits, dedupe, stale invalidation, reset/dispose and defaults are implemented with targeted tests and phone measurements.
- Budget compressed page bytes and decoded images separately. Tune the window against device memory and measurement; avoid full-resolution decoding when dimensions are unknown by resolving dimensions before decode where possible. **Byte cache and decode bounds are separate; horizontal lazy pages now recompute bounds after metadata resolves. Decoded-image retention outside the window is still unbounded and is the next optimization.**
- Apply appropriate viewport-based decode sizing to vertical pages while retaining acceptable zoom quality. Revisit decode sizes when viewport, fit mode, pixel ratio, or zoom changes. **Horizontal defaults kept at headroom 1.5 and 2048 px cap after offline zoom quality check; vertical and device zoom validation remain.**
- Bound the lifetime of vertical page keys and transformation controllers. Verify mixed-height jumps, page tracking, scroll restoration, and placeholder-to-image layout changes. **Outstanding.**
- Keep preview thumbnails low-resolution and ensure their requests cannot evict or delay the visible page. **Preview thumbnails still use cacheWidth 104; contention with the new queue not yet measured.**

**Done when:** fast navigation stays responsive without unbounded in-flight work or cache growth; vertical and horizontal modes retain correct position and usable zoom; measurements show the impact. **Horizontal queue shows impact on synthetic CBZ; cache growth, vertical, real comics, zoom, and CBR remain open.**

## 6. Verify and roll out

- Add targeted Rust and Flutter tests for order, duplicate names, size limits, corrupt entries, source lifecycle, cache eviction, request deduplication, cover backfill, navigation, and restoration. Exercise both formats and both reader modes; include real-world CBR fixtures where licensing permits.
- Run the relevant comic and engine tests, Rust tests, and a profile-mode device benchmark against the baseline. Record median and tail latency, peak memory, and any regressions; do not treat synthetic fixture results as device performance evidence.
- Ship in stages: CBZ first, then CBR after backend validation, then scheduling and rendering tuning as evidence supports. Retain a practical rollback path until real-device testing confirms the new sources.

**Completion criteria:** no correctness regressions in supported archives, bounded resource use on large books, and documented improvement against the agreed baseline and targets. Open unsupported-format or solid-RAR limitations must be explicit.
