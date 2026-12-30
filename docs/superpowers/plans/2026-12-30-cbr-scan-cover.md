# CBR Scan Cover Extraction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make CBR metadata extraction during scan return the first natural-sorted page as the cover when that read is cheap and bounded, while preserving retryable I/O failures and deferring expensive or over-budget solid-archive covers to the existing open-time fallback.

**Architecture:** `rust/src/epub/comic.rs::extract_metadata_cbr` opens a metadata-specific `CbrPageSource::open_for_metadata` wrapper and asks `read_cover_for_scan` for page index 0. Non-solid archives read page 0 directly. Solid archives read page 0 only when the declared decoded bytes before that member are at most `MAX_SOLID_COVER_PREDECESSOR_BYTES` (4 MiB); above that bound, or when the bounded read itself hits an `rars` resource limit, scan returns no cover and the existing open-time backfill fills it later. `CbrPageSource::open` stays unchanged for reader callers. Metadata-only error mapping keeps I/O and source-change failures under a transient `COMIC_ERROR` prefix, separate from permanent `INVALID_ARCHIVE` failures. Dart uses `isRustCorruptCbrMetadataFailure` for metadata only, leaving the reader's `isRustCorruptCbrFailure` and the shared Rust reader open mapping unchanged.

**Tech Stack:** Rust, `rars` 0.10.2, flutter_rust_bridge, Dart/Flutter, `flutter_test`, Drift.

**Spec:** The user request is "with the current cbr engine can we extract first page for cover during scan", followed by two plan reviews requiring a bounded scan-budget policy, metadata-scoped Rust error mapping, durable tests in allowed paths, and an end-to-end over-bound solid fallback test. This plan is the revised design record.

## Research Findings

- Scan imports call `LibraryService._extractMetadataInto`, which calls `EpubEngine.extractMetadata`.
- `RustEpubEngine._extractCbrMetadata` calls the existing FFI `extractMetadataCbr`.
- `comic::extract_metadata_cbr` currently returns only the filename title and series. Its comment still names the retired Dart `rar` plugin, which can only extract whole archives.
- `CbrPageSource::open` indexes image entries and natural-sorts them. `parse_cbr` already uses the same first page as its cover. `CbrPageSource::open` is also used by the reader, so changing its shared error mapping would change reader behavior.
- `CbrPageSource::open` maps every unrecognized `rars` open error to `INVALID_ARCHIVE: Not a valid CBR/RAR archive: ...`, including `rars::ErrorKind::Io` and `SourceChanged`. Metadata needs a separate open path that preserves those as transient without changing reader behavior.
- `CbrPageSource::read_page` decodes solid predecessors with the total-output limit removed. Reading page 0 from a solid CBR can decode many earlier members if the natural-first page is late in archive order. Scan needs a declared-size gate before reading.
- A bounded solid read can still fail with `rars::ErrorKind::ResourceLimit` because of scan-specific output/workspace/filter limits while the reader could open the same archive under its own settings. Those scan-budget failures must return `Ok(None)` and defer to open-time backfill, not become permanent metadata failures.
- `EpubDtoMapper.toParsedMetadata` already downscales `MetadataDto.cover_bytes` off the UI isolate. `LibraryService._extractMetadataInto` saves a non-empty cover returned by metadata extraction.
- `ComicReaderController._backfillComicCover` fills a missing comic cover from page 0 when the comic is opened. That remains the fallback for old library rows and for solid CBRs whose scan cover is deferred.
- No FFI signature changes are needed, so no `flutter_rust_bridge` regeneration is required.

## Global Constraints

- Do not add packages.
- Do not change FFI signatures or generated `frb_generated` files.
- Do not change `CbrPageSource::open` behavior or `isRustCorruptCbrFailure`. The new transient open mapping is exposed only through `CbrPageSource::open_for_metadata`, used by `extract_metadata_cbr`.
- Do not extract every CBR page during metadata extraction. Non-solid archives read only page 0.
- For solid archives, scan reads page 0 only when the declared decoded size of all preceding non-directory, non-redirection members is at most `MAX_SOLID_COVER_PREDECESSOR_BYTES = 4 * 1024 * 1024`.
- If the predecessor declared size is above that bound, or the bounded page-0 read returns an `rars` `ResourceLimit` error, `read_cover_for_scan` returns `Ok(None)`. Metadata then stores no cover and open-time backfill fills it later. This is the explicit tradeoff: some solid CBRs show a placeholder in the library until opened.
- Keep cover downscaling in Dart through `EpubDtoMapper`; Rust returns raw first-page bytes when a scan cover is available.
- Keep natural-sort order identical to `parse_cbr` and CBZ metadata: index 0 is the first image entry after natural sorting, not the first archive entry.
- Preserve transient CBR metadata open/read failures as retryable. Only permanent archive conditions become `FormatException` in metadata extraction.
- Repository test policy remains: do not stage files under `test/` or files ending in `_test.dart`. Durable Rust tests go under the existing tracked `rust/tests/` and fixtures under `rust/tests/fixtures/`. Durable Dart checks go in the tracked file `tool/cbr_scan_cover_checks.dart`, which is outside `test/` and does not end in `_test.dart`; run it explicitly with `flutter test tool/cbr_scan_cover_checks.dart`. Do not request or assume an exception to commit `test/` files.
- Solidity and permissions checks run on Unix. Skip the permission-denied assertion when the test process can still read a `000` file, such as when running as root.

## Review Focus

- A CBR whose archive order puts `page10.png` before `page1.png` must use `page1.png` as the cover, not the archive-order first entry. Covered by Rust metadata tests and the Dart normal-scan check.
- A solid CBR with substantial predecessors must not make scan decode the whole archive. Up to the 4 MiB predecessor bound it returns the correct cover; above the bound it returns no cover and open-time backfill fills it. Covered by solid Rust tests and the over-bound solid scan-plus-open check.
- A real scan-budget `ResourceLimit` from `rars` must return `Ok(None)`, not become a permanent `FormatException`. Covered by unit tests over real `rars::Error` resource-limit variants and the over-bound solid fallback test.
- A real archive-open I/O failure after the filesystem check, such as `chmod 000` on a readable-by-stat file, must produce a transient error through the metadata-only open path. The metadata worker must keep the book incomplete and retry successfully after permissions are restored. Covered by a Rust `open_for_metadata` test and a Dart worker retry check.
- A real page-read failure whose message lacks `Not a valid CBR`, by corrupting the stored page payload, must become `FormatException` and mark the worker's book complete without retrying forever. Covered by a Rust error test and a Dart worker permanent-failure check.
- Reader behavior must stay unchanged: `CbrPageSource::open` keeps its old mapping, and `isRustCorruptCbrFailure` still returns false for a CbrPageSource `INVALID_ARCHIVE` read message while the metadata helper returns true. Covered by scoped-method assertions and helper tests.
- An existing CBR library row with no cover, including one whose scan cover was deferred by the over-bound solid policy, must get a cover when opened through `ComicReaderController.loadComicPages`. Covered by an end-to-end controller check using the over-bound solid fixture.

---

### Task 1: Add metadata-only CBR open mapping, bounded scan cover reads, and tracked fixtures

**Files:**
- Modify: `rust/src/epub/comic.rs` (`CbrPageSource`, new metadata-only open wrapper, `read_cover_for_scan`, scan-budget outcome helper, new constant, `extract_metadata_cbr`, doc comments, inline Rust unit tests)
- Modify: `rust/src/api/epub.rs:227-234` (FFI doc comment)
- Modify: `rust/examples/build_cbr_fixture.rs` (also emit the over-bound solid fixture)
- Add: `rust/tests/fixtures/cbr_over_bound_solid.cbr` (checked-in deterministic fixture)
- Test: `rust/tests/comic_fixtures.rs` (tracked integration tests)

**Interfaces:**
- Consumes: existing `CbrPageSource::open(path, scratch_dir)` internals and `rars::Archive::members()` metadata.
- Produces: `pub const MAX_SOLID_COVER_PREDECESSOR_BYTES: u64 = 4 * 1024 * 1024`.
- Produces: `pub fn CbrPageSource::open_for_metadata(path: &str) -> Result<Self, String>`. It uses the same index/limit logic as `CbrPageSource::open` with no scratch directory, but maps `rars::ErrorKind::Io` and `SourceChanged` during archive open to `COMIC_ERROR: Cannot open CBR: {e}`. `CbrPageSource::open` keeps its existing mapping unchanged.
- Produces: `pub fn read_cover_for_scan(&self, max_solid_predecessor_bytes: u64) -> Result<Option<Vec<u8>>, String>`.
  - Non-solid archive: returns `Ok(Some(page_0_bytes))` through `read_page(0)`.
  - Solid archive: sums `unpacked_size` for non-directory, non-redirection members whose archive index is less than page 0's `member_index`. If that sum exceeds `max_solid_predecessor_bytes`, returns `Ok(None)` without decoding. Otherwise reads page 0 with `with_max_total_output_bytes(predecessor_sum + page_0.unpacked_size)`.
  - Bounded solid read outcome: `Ok(bytes)` returns `Ok(Some(bytes))`; `rars::ErrorKind::ResourceLimit` returns `Ok(None)`; all other read errors map through `map_rars_error` and return `Err`, so corrupt page data remains a permanent error and I/O remains transient `LIMIT_STORAGE`.
- Produces: `extract_metadata_cbr(path: &str) -> Result<MetadataDto, String>` using `CbrPageSource::open_for_metadata(path)` and `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, with filename-derived `title`, `series_name`, and `series_index`. It strips the `NOT_FOUND: ` prefix like CBZ metadata. `cover_bytes` is `Some` only when `read_cover_for_scan` returns `Some`.

- [ ] **Step 1: Add deterministic over-bound solid fixture generation**

Extend `rust/examples/build_cbr_fixture.rs` to also write `rust/tests/fixtures/cbr_over_bound_solid.cbr`. The fixture is a RAR5 `solid(true)` archive with two members in archive order:

```rust
("page10.png", vec![0u8; (4 * 1024 * 1024) + 1]),
("page1.png", png(4, 4, (200, 30, 30))),
```

Compress the fixture so the checked-in file stays small; do not force stored mode for this second output. `page10.png` is larger than `MAX_SOLID_COVER_PREDECESSOR_BYTES`, and natural sorting puts `page1.png` first, so scan must defer its cover. Run:

```sh
cargo run -p rust_lib_burrow --example build_cbr_fixture
```

- [ ] **Step 2: Add failing Rust unit and integration tests**

In `rust/src/epub/comic.rs`'s `#[cfg(test)] mod tests`, add unit tests for the scan-budget outcome helper using real `rars` errors:

```rust
#[test]
fn scan_cover_resource_limits_defer_to_open() {
    let total = rars::Error::TotalOutputLimitExceeded {
        limit: 1024,
        required: 2048,
        used: 1024,
    };
    let dictionary = rars::Error::Rar50DictionaryLimitExceeded {
        limit: 1024,
        required: 2048,
    };
    assert_eq!(scan_cover_read_outcome(Err(total), "reading page page1.png").unwrap(), None);
    assert_eq!(scan_cover_read_outcome(Err(dictionary), "reading page page1.png").unwrap(), None);
}

#[test]
fn scan_cover_non_resource_errors_remain_errors() {
    let bad = rars::Error::InvalidHeader("bad page data");
    let err = scan_cover_read_outcome(Err(bad), "reading page page1.png").unwrap_err();
    assert!(err.starts_with("INVALID_ARCHIVE: reading page page1.png"), "{err}");
}
```

In `rust/tests/comic_fixtures.rs`, add a solid-aware RAR helper using `rars::Builder::new(rars::ArchiveVersion::Rar50).solid(solid)` and these integration tests:

```rust
#[test]
fn cbr_metadata_uses_natural_first_page_and_skips_cheap_solid_predecessor() {
    let page10 = png_bytes(6, 8);
    let page1 = png_bytes(4, 4);
    let normal = write_test_cbr(
        &[("page10.png", &page10), ("page1.png", &page1)],
        false,
    );
    assert_eq!(
        extract_metadata_cbr(&normal).unwrap().cover_bytes.as_deref(),
        Some(page1.as_slice())
    );
    std::fs::remove_file(&normal).ok();

    let solid = write_test_cbr(
        &[("page10.png", &page10), ("page1.png", &page1)],
        true,
    );
    assert_eq!(
        extract_metadata_cbr(&solid).unwrap().cover_bytes.as_deref(),
        Some(page1.as_slice())
    );
    std::fs::remove_file(&solid).ok();
}

#[test]
fn cbr_metadata_reads_cover_through_allowed_substantial_predecessor() {
    let predecessor = vec![0u8; 2 * 1024 * 1024];
    let page1 = png_bytes(4, 4);
    let path = write_test_cbr(
        &[("page10.png", &predecessor), ("page1.png", &page1)],
        true,
    );
    let metadata = extract_metadata_cbr(&path).unwrap();
    assert_eq!(metadata.cover_bytes.as_deref(), Some(page1.as_slice()));
    std::fs::remove_file(&path).ok();
}

#[test]
fn cbr_metadata_defers_over_bound_solid_cover() {
    let fixture = format!(
        "{}/tests/fixtures/cbr_over_bound_solid.cbr",
        env!("CARGO_MANIFEST_DIR")
    );
    assert_eq!(extract_metadata_cbr(&fixture).unwrap().cover_bytes, None);
}

#[test]
fn cbr_metadata_rejects_corrupt_page_payload_without_legacy_phrase() {
    let mut bytes = std::fs::read(fixture("mini.cbr")).unwrap();
    let last_png = bytes
        .windows(8)
        .rposition(|w| w == b"\x89PNG\r\n\x1a\n")
        .expect("mini.cbr has stored PNG payloads");
    bytes[last_png + 32] ^= 0xFF;
    let path = write_temp_file("burrow-cbr-corrupt-page.cbr", &bytes);
    let err = extract_metadata_cbr(&path).unwrap_err();
    assert!(err.starts_with("INVALID_ARCHIVE: reading page page1.png"), "{err}");
    assert!(!err.contains("Not a valid CBR"));
    std::fs::remove_file(&path).ok();
}

#[cfg(unix)]
#[test]
fn cbr_metadata_open_permission_error_stays_transient_and_reader_mapping_is_unchanged() {
    use std::os::unix::fs::PermissionsExt;
    let locked = write_temp_file(
        "burrow-cbr-locked.cbr",
        &std::fs::read(fixture("mini.cbr")).unwrap(),
    );
    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o000)).unwrap();
    if std::fs::File::open(&locked).is_ok() {
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o644)).unwrap();
        std::fs::remove_file(&locked).ok();
        return;
    }

    let metadata_err = CbrPageSource::open_for_metadata(&locked).err().expect("metadata open fails");
    assert!(metadata_err.starts_with("COMIC_ERROR: Cannot open CBR:"), "{metadata_err}");
    assert!(!metadata_err.contains("INVALID_ARCHIVE"));

    let reader_err = CbrPageSource::open(&locked, None).err().expect("reader open fails");
    assert!(reader_err.starts_with("INVALID_ARCHIVE: Not a valid CBR/RAR archive"), "{reader_err}");
    assert!(!reader_err.starts_with("COMIC_ERROR:"));

    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o644)).unwrap();
    std::fs::remove_file(&locked).ok();
}
```

- [ ] **Step 3: Run the Rust tests and verify they fail**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: FAIL because `extract_metadata_cbr` has no bounded cover path, `open_for_metadata` does not exist, and the metadata permission failure starts with `INVALID_ARCHIVE`.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests::scan_cover`

Expected: FAIL because `scan_cover_read_outcome` does not exist.

- [ ] **Step 4: Implement the Rust changes in `rust/src/epub/comic.rs`**

Refactor `CbrPageSource::open` internals into a private helper with a flag for metadata-only transient-I/O mapping. `CbrPageSource::open` calls the helper with reader mapping unchanged. Add `CbrPageSource::open_for_metadata(path)` calling the same helper with no scratch directory and metadata transient mapping.

The metadata mapping is only:

```rust
rars::ErrorKind::Io | rars::ErrorKind::SourceChanged => {
    format!("COMIC_ERROR: Cannot open CBR: {e}")
}
```

Keep the existing password, resource-limit, invalid-archive, and fallback arms identical. The reader path keeps mapping unrecognized open errors exactly as today.

Add `MAX_SOLID_COVER_PREDECESSOR_BYTES`, `read_cover_for_scan`, and the pure helper:

```rust
fn scan_cover_read_outcome(
    result: Result<Vec<u8>, rars::Error>,
    context: &str,
) -> Result<Option<Vec<u8>>, String> {
    match result {
        Ok(bytes) => Ok(Some(bytes)),
        Err(error) if error.kind() == rars::ErrorKind::ResourceLimit => Ok(None),
        Err(error) => Err(map_rars_error(&error, context)),
    }
}
```

For the solid path, compute the declared predecessor sum from archive member metadata before decoding. Return `Ok(None)` when the predecessor sum exceeds the bound. Otherwise take the same `read_lock` as `read_page`, call `archive.read_member_at_with_options` with the bounded total output, and pass the result through `scan_cover_read_outcome`. Non-solid calls `read_page(0).map(Some)`.

Change `extract_metadata_cbr` to use `CbrPageSource::open_for_metadata`, call `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, and place the resulting `Option<Vec<u8>>` directly in `cover_bytes`.

Update doc comments in `comic.rs` and `rust/src/api/epub.rs` with the actual policy: non-solid archives read only page 0; solid archives read page 0 only within the 4 MiB predecessor bound; larger solid predecessors or scan-budget resource limits defer the cover to open-time backfill.

- [ ] **Step 5: Run the Rust tests and verify they pass**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] **Step 6: Format and commit Rust production, fixture, and tracked tests**

Run: `cargo fmt --manifest-path rust/Cargo.toml`

```bash
git add rust/src/epub/comic.rs rust/src/api/epub.rs \
  rust/examples/build_cbr_fixture.rs \
  rust/tests/comic_fixtures.rs rust/tests/fixtures/cbr_over_bound_solid.cbr
git commit -m "feat(comic): bound CBR scan cover reads"
```

---

### Task 2: Add metadata-only Dart classification and tracked scan checks

**Files:**
- Modify: `lib/services/epub/rust_epub_engine.dart` (`_extractCbrMetadata`, new `isRustCorruptCbrMetadataFailure`, doc comments; do not change `isRustCorruptCbrFailure`)
- Modify: `lib/services/library_service.dart` (`setCoverIfMissing` comment only)
- Add: `tool/cbr_scan_cover_checks.dart` (tracked Dart verification checks)

**Interfaces:**
- Consumes: `rust.extractMetadataCbr(path: path)`, which now returns a cover when allowed and throws stable Rust prefixes on failure.
- Produces: `isRustCorruptCbrMetadataFailure(Object error) -> bool`. It returns false for an existing `FormatException`; otherwise true when `isRustCorruptCbrFailure(error)` is true or the message contains `INVALID_ARCHIVE`, `PASSWORD_REQUIRED`, `LIMIT_ARCHIVE`, `LIMIT_METADATA`, `LIMIT_PAGE`, or `LIMIT_WORKSPACE`. It does not match `COMIC_ERROR`, `NOT_FOUND`, `Cannot open CBR`, or `LIMIT_STORAGE`.
- Produces: `_extractCbrMetadata(String path) -> Future<ParsedMetadata>` that converts `isRustCorruptCbrMetadataFailure(e)` errors to `FormatException` and rethrows all others unchanged.

- [ ] **Step 1: Write the tracked Dart checks in `tool/cbr_scan_cover_checks.dart`**

Use a fake `PathProviderPlatform`, in-memory `AppDatabase.forTesting`, `SharedPreferences.setMockInitialValues({})`, and a `LibraryService` helper that subscribes to the next `MetadataStatusType.completed` before importing. Add checks for:

1. Normal `mini.cbr` metadata through `RustEpubEngine.extractMetadata` returns a non-null downscaled cover equal to `prepareCover(raw.coverBytes)` and raw cover equal to `(await rust.parseCbr(path: path)).pages.first.imageBytes`.

2. Corrupt page payload produces a real permanent error without the legacy phrase:

```dart
final bytes = File('test/fixtures/epub/mini.cbr').readAsBytesSync();
final lastPng = lastPngOffset(bytes);
bytes[lastPng + 32] ^= 0xFF;
final corrupt = File('${tmp.path}/corrupt-page.cbr')
  ..writeAsBytesSync(bytes);
await expectLater(
  const RustEpubEngine().extractMetadata(corrupt.path),
  throwsA(isA<FormatException>()),
);
```

Define `lastPngOffset(List<int> bytes)` in the checks file by scanning for the 8-byte PNG signature `[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]` and returning the last matching offset. Assert the split classification:

```dart
const readFailure = 'INVALID_ARCHIVE: reading page page1.png: checksum mismatch';
expect(isRustCorruptCbrFailure(readFailure), isFalse);
expect(isRustCorruptCbrMetadataFailure(readFailure), isTrue);
expect(isRustCorruptCbrMetadataFailure('COMIC_ERROR: Cannot open CBR: Permission denied'), isFalse);
expect(isRustCorruptCbrMetadataFailure('LIMIT_STORAGE: reading page: disk full'), isFalse);
```

3. Worker permanent-failure outcome: import the corrupted CBR, await the next metadata completed event, and assert `book.metadataComplete == true` and `book.coverPath == null`.

4. Worker retryable I/O outcome on Unix when permissions are enforced: copy `mini.cbr`, `chmod 000`, import, await completed, assert `book.metadataComplete == false` and `book.coverPath == null`. Restore `chmod 644`, call `service.resumeMetadataExtraction()`, await the next completed event, then assert `book.metadataComplete == true`, `book.coverPath != null`, and the cover file exists. Skip this check if opening the `000` file still succeeds, such as when running as root.

- [ ] **Step 2: Run the tracked checks and verify the classification checks fail**

Run: `flutter test tool/cbr_scan_cover_checks.dart`

Expected: The corrupt payload error is rethrown as a raw string instead of `FormatException`. If Task 1 is already applied, the permission retry check should pass.

- [ ] **Step 3: Implement the Dart metadata classifier in `lib/services/epub/rust_epub_engine.dart`**

Keep `isRustCorruptCbrFailure` exactly as it is. Add:

```dart
bool isRustCorruptCbrMetadataFailure(Object error) {
  if (error is FormatException) return false;
  if (isRustCorruptCbrFailure(error)) return true;
  final message = error.toString();
  return message.contains('INVALID_ARCHIVE') ||
      message.contains('PASSWORD_REQUIRED') ||
      message.contains('LIMIT_ARCHIVE') ||
      message.contains('LIMIT_METADATA') ||
      message.contains('LIMIT_PAGE') ||
      message.contains('LIMIT_WORKSPACE');
}
```

Make `_extractCbrMetadata` mirror `_extractCbzMetadata` but call `isRustCorruptCbrMetadataFailure(e)` in its catch block. Do not modify `_parseComic` or `isRustCorruptCbrFailure`.

Update Dart comments that still describe CBR covers as always deferred: CBR covers are extracted when page 0 is within the scan bound, and solid archives above the bound or scans whose cover read hits a scan-budget resource limit fall back to open-time backfill. Update the `LibraryService.setCoverIfMissing` comment to describe it as the fallback for missing covers, including deferred solid CBRs and older CBR imports.

- [ ] **Step 4: Run the tracked checks and analyzer**

Run: `flutter test tool/cbr_scan_cover_checks.dart`

Expected: PASS.

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart tool/cbr_scan_cover_checks.dart`

Expected: No issues.

- [ ] **Step 5: Commit Dart production plus tracked checks**

```bash
git add lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart \
  tool/cbr_scan_cover_checks.dart
git commit -m "fix(metadata): classify CBR scan cover failures"
```

---

### Task 3: Verify over-bound solid CBR scan deferral and open-time fallback end to end

**Files:**
- Modify: `tool/cbr_scan_cover_checks.dart` (add the end-to-end fallback check from Task 2)

**Interfaces:**
- Consumes: `LibraryService.importFileFast`, `MetadataStatusType.completed`, `ComicReaderController.loadComicPages`, `LibraryService.debugAttachDatabase`, `LibraryService.debugAddAll`, and `rust/tests/fixtures/cbr_over_bound_solid.cbr`.
- Produces: no production changes. The check proves that scan leaves the over-bound solid CBR coverless and that opening it through the controller backfills the cover.

- [ ] **Step 1: Add the end-to-end over-bound solid check**

Copy `rust/tests/fixtures/cbr_over_bound_solid.cbr` to `Saga #054.cbr` in the temp directory. Import through `LibraryService.importFileFast` with the metadata-completed listener already subscribed:

```dart
final book = await service.importFileFast(cbr.path);
await waitForNextMetadataCompleted();
expect(book!.metadataComplete, isTrue);
expect(book.coverPath, isNull);
```

Now create the controller and attach the cover listener before calling `loadComicPages`:

```dart
final ctrl = ComicReaderController(
  book: book,
  settings: ReaderSettings(),
  library: service,
);
final coverReady = Completer<void>();
void onChange() {
  if ((service.bookById(book.id) ?? book).coverPath != null &&
      !coverReady.isCompleted) {
    coverReady.complete();
  }
}
service.addListener(onChange);
addTearDown(() => service.removeListener(onChange));

await ctrl.loadComicPages();
expect(ctrl.comicError, isNull);
onChange();
await coverReady.future.timeout(const Duration(seconds: 30));

final savedCover = (service.bookById(book.id) ?? book).coverPath;
expect(savedCover, isNotNull);
expect(File(savedCover!).existsSync(), isTrue);
ctrl.dispose();
```

The 30 second timeout allows solid extraction of the 4 MiB+ predecessor on slower hosts. This check covers the real over-bound solid scan deferral path and the controller's open-time backfill together.

- [ ] **Step 2: Run the updated tracked checks**

Run: `flutter test tool/cbr_scan_cover_checks.dart`

Expected: PASS.

- [ ] **Step 3: Commit the end-to-end check**

```bash
git add tool/cbr_scan_cover_checks.dart
git commit -m "test(comic): backfill deferred solid CBR covers on open"
```

---

## Final Verification

- [ ] Run Rust tests:

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] Run Dart tracked checks and existing related tests:

Run: `flutter test tool/cbr_scan_cover_checks.dart test/comic_controller_test.dart test/library_service_test.dart test/epub_engine/cbr_rust_test.dart`

Expected: PASS.

- [ ] Run analyzer on touched Dart files and tracked checks:

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart tool/cbr_scan_cover_checks.dart`

Expected: No issues.

- [ ] Confirm no restricted test paths or generated FFI files were staged:

Run: `git status --short`

Expected: Only intended production files, `rust/tests/` files, and `tool/cbr_scan_cover_checks.dart` are modified. No `test/` files, no `_test.dart` files, and no `frb_generated` diff.
