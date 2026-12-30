# CBR Scan Cover Extraction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make CBR metadata extraction during scan return the first natural-sorted page as the cover when that read is cheap and bounded, while preserving retryable I/O failures and deferring expensive solid-archive covers to the existing open-time fallback.

**Architecture:** `rust/src/epub/comic.rs::extract_metadata_cbr` opens the existing `CbrPageSource` with no scratch directory and asks a new `read_cover_for_scan` method for page index 0. Non-solid archives read page 0 directly. Solid archives read page 0 only when the declared decoded bytes before that member are at most `MAX_SOLID_COVER_PREDECESSOR_BYTES` (4 MiB); otherwise metadata returns no cover and the existing open-time backfill fills it later. Rust open errors keep I/O failures under a transient `COMIC_ERROR` prefix, separate from permanent `INVALID_ARCHIVE` failures. Dart uses a metadata-only classifier for CBR archive errors, leaving the reader's `isRustCorruptCbrFailure` behavior unchanged.

**Tech Stack:** Rust, `rars` 0.10.2, flutter_rust_bridge, Dart/Flutter, `flutter_test`, Drift.

**Spec:** The user request is "with the current cbr engine can we extract first page for cover during scan", followed by a plan review requiring bounded solid handling, real transient-versus-permanent tests, scoped reader behavior, and durable integration coverage. This plan is the revised design record.

## Research Findings

- Scan imports call `LibraryService._extractMetadataInto`, which calls `EpubEngine.extractMetadata`.
- `RustEpubEngine._extractCbrMetadata` calls the existing FFI `extractMetadataCbr`.
- `comic::extract_metadata_cbr` currently returns only the filename title and series. Its comment still names the retired Dart `rar` plugin, which can only extract whole archives.
- The current `rars` engine exposes `CbrPageSource::open`, which indexes image entries and natural-sorts them. `parse_cbr` already uses the same first page as its cover.
- `CbrPageSource::open` currently sends every unrecognized `rars` open error to `INVALID_ARCHIVE: Not a valid CBR/RAR archive: ...`. That includes `rars::ErrorKind::Io` and `SourceChanged`, which can be transient failures after the initial filesystem check. Those must stay retryable.
- `CbrPageSource::read_page` decodes solid predecessors with the total-output limit removed. Reading page 0 from a solid CBR can therefore decode many earlier members if the natural-first page is late in archive order. Scan needs a declared-size gate before reading.
- `EpubDtoMapper.toParsedMetadata` already downscales `MetadataDto.cover_bytes` off the UI isolate. `LibraryService._extractMetadataInto` saves a non-empty cover returned by metadata extraction.
- `ComicReaderController._backfillComicCover` already fills a missing comic cover from page 0 when the comic is opened. That remains the fallback for old library rows and for solid CBRs whose scan cover is deferred.
- `isRustCorruptCbrFailure` is shared by reader parse and metadata. The new CbrPageSource prefixes must be handled by a separate metadata classifier so reader classification does not change.
- No FFI signature changes are needed, so no `flutter_rust_bridge` regeneration is required.

## Global Constraints

- Do not add packages.
- Do not change FFI signatures or generated `frb_generated` files.
- Do not extract every CBR page during metadata extraction. Non-solid archives read only page 0.
- For solid archives, scan reads page 0 only when the declared decoded size of all preceding non-directory, non-redirection members is at most `MAX_SOLID_COVER_PREDECESSOR_BYTES = 4 * 1024 * 1024`. Above that bound, metadata returns no cover and defers to open-time backfill. This is the explicit tradeoff: some solid CBRs show a placeholder in the library until opened.
- Keep cover downscaling in Dart through `EpubDtoMapper`; Rust returns raw first-page bytes when a scan cover is available.
- Keep `isRustCorruptCbrFailure` and reader parse behavior unchanged. Add `isRustCorruptCbrMetadataFailure` for metadata extraction only.
- Preserve transient CBR open/read failures as retryable. Only permanent archive conditions become `FormatException` in metadata extraction.
- Keep natural-sort order identical to `parse_cbr` and CBZ metadata: index 0 is the first image entry after natural sorting, not the first archive entry.
- The plan review explicitly requires durable regression coverage. This work commits its focused Rust and Dart tests, using the exception for tests when the user explicitly asks to include them. Do not stage unrelated tests.
- Solidity and permissions tests run on Unix. Skip the permission-denied assertion when the test process can still read a `000` file, such as when running as root.

## Review Focus

- A CBR whose archive order puts `page10.png` before `page1.png` must use `page1.png` as the cover, not the archive-order first entry. Covered by Rust metadata tests and the Dart metadata test.
- A solid CBR with substantial predecessors must not make scan decode the whole archive. Up to the 4 MiB predecessor bound it returns the correct cover; above the bound it returns no cover and open-time backfill fills it. Covered by solid Rust tests and an old-CBR open test.
- A real archive-open I/O failure after the filesystem check, such as `chmod 000` on a readable-by-stat file, must produce a transient error. The engine must not turn it into `FormatException`, and the metadata worker must keep the book incomplete and retry successfully after permissions are restored. Covered by a Rust open-error test and a Dart worker retry test.
- A real page-read failure whose message lacks `Not a valid CBR`, by corrupting the stored page payload, must become `FormatException` and mark the worker's book complete without retrying forever. Covered by a Rust error test and a Dart worker permanent-failure test.
- Expanding metadata classification must not change reader classification. Covered by an assertion that `isRustCorruptCbrFailure` still returns false for a CbrPageSource `INVALID_ARCHIVE` read message while the metadata helper returns true.
- An existing CBR library row with no cover must still get a cover when opened through `ComicReaderController.loadComicPages`, not only through a direct `setCoverIfMissing` call. Covered by a real controller open test.

---

### Task 1: Preserve I/O errors and bound solid CBR scan covers in Rust

**Files:**
- Modify: `rust/src/epub/comic.rs` (`CbrPageSource::open`, new `read_cover_for_scan`, new constant, `extract_metadata_cbr`, doc comments)
- Modify: `rust/src/api/epub.rs:227-234` (FFI doc comment)
- Test: `rust/tests/comic_fixtures.rs` (tracked integration tests)

**Interfaces:**
- Consumes: `CbrPageSource::open(path: &str, scratch_dir: Option<&str>) -> Result<Self, String>`, `CbrPageSource::is_solid`, `CbrPageSource::read_page`, and `rars::Archive::members()` metadata.
- Produces: `pub const MAX_SOLID_COVER_PREDECESSOR_BYTES: u64 = 4 * 1024 * 1024`.
- Produces: `pub fn read_cover_for_scan(&self, max_solid_predecessor_bytes: u64) -> Result<Option<Vec<u8>>, String>` on `CbrPageSource`.
  - Non-solid archive: returns `Ok(Some(page_0_bytes))`.
  - Solid archive: sums `unpacked_size` for non-directory, non-redirection members whose archive index is less than page 0's `member_index`. If the sum exceeds `max_solid_predecessor_bytes`, returns `Ok(None)` without decoding. Otherwise reads page 0 with `with_max_total_output_bytes(predecessor_sum + page_0.unpacked_size)` and returns `Ok(Some(bytes))`.
- Produces: `extract_metadata_cbr(path: &str) -> Result<MetadataDto, String>` with `cover_bytes` from `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, plus filename-derived `title`, `series_name`, and `series_index`. It strips the `NOT_FOUND: ` prefix like CBZ metadata.
- Open error prefixes: `Io` and `SourceChanged` become `COMIC_ERROR: Cannot open CBR: {e}`. Existing password, resource-limit, invalid-archive, and unsupported-format mappings stay unchanged.

- [ ] **Step 1: Add failing Rust integration tests in `rust/tests/comic_fixtures.rs`**

Add a RAR helper that accepts a `solid: bool` flag and uses `rars::Builder::new(rars::ArchiveVersion::Rar50).solid(solid)`. Add these tests:

```rust
#[test]
fn cbr_metadata_uses_natural_first_page_and_skips_cheap_solid_predecessor() {
    let page10 = png_bytes(6, 8);
    let page1 = png_bytes(4, 4);
    let path = write_test_cbr(
        &[("page10.png", &page10), ("page1.png", &page1)],
        false,
    );
    let metadata = extract_metadata_cbr(&path).unwrap();
    assert_eq!(metadata.cover_bytes.as_deref(), Some(page1.as_slice()));
    std::fs::remove_file(&path).ok();

    let path = write_test_cbr(
        &[("page10.png", &page10), ("page1.png", &page1)],
        true,
    );
    let metadata = extract_metadata_cbr(&path).unwrap();
    assert_eq!(metadata.cover_bytes.as_deref(), Some(page1.as_slice()));
    std::fs::remove_file(&path).ok();
}

#[test]
fn cbr_metadata_defers_solid_cover_when_predecessors_exceed_scan_bound() {
    let large_predecessor = vec![0u8; MAX_SOLID_COVER_PREDECESSOR_BYTES as usize + 1];
    let page1 = png_bytes(4, 4);
    let path = write_test_cbr(
        &[("page10.png", &large_predecessor), ("page1.png", &page1)],
        true,
    );
    let metadata = extract_metadata_cbr(&path).unwrap();
    assert_eq!(metadata.cover_bytes, None);
    std::fs::remove_file(&path).ok();
}

#[test]
fn cbr_metadata_reads_cover_through_substantial_allowed_predecessor() {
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
fn cbr_open_permission_error_stays_transient() {
    use std::os::unix::fs::PermissionsExt;
    let path = fixture("mini.cbr");
    let locked = write_temp_file(
        "burrow-cbr-locked.cbr",
        &std::fs::read(&path).unwrap(),
    );
    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o000)).unwrap();
    let still_readable = std::fs::File::open(&locked).is_ok();
    if still_readable {
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o644)).unwrap();
        std::fs::remove_file(&locked).ok();
        return;
    }
    let err = CbrPageSource::open(&locked, None).err().expect("open fails");
    assert!(err.starts_with("COMIC_ERROR: Cannot open CBR:"), "{err}");
    assert!(!err.contains("INVALID_ARCHIVE"));
    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o644)).unwrap();
    std::fs::remove_file(&locked).ok();
}
```

Add a small `png_bytes(width, height)` and `write_temp_file(name, bytes)` helper in the integration test. Keep the existing corruption checks for garbage and no-image archives in `rust/src/epub/comic.rs` inline tests if already present.

- [ ] **Step 2: Run the Rust tests and verify they fail**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: FAIL because `extract_metadata_cbr` has no `cover_bytes`, no solid bound exists, and the permission error starts with `INVALID_ARCHIVE`.

- [ ] **Step 3: Implement the Rust changes in `rust/src/epub/comic.rs`**

In `CbrPageSource::open`, map transient reader failures separately:

```rust
rars::ErrorKind::Io | rars::ErrorKind::SourceChanged => {
    format!("COMIC_ERROR: Cannot open CBR: {e}")
}
```

Keep the existing `PasswordRequired | BadPassword`, `UnsupportedFormat | InvalidArchive`, `ResourceLimit`, and fallback arms. Add `MAX_SOLID_COVER_PREDECESSOR_BYTES` and `read_cover_for_scan` on `CbrPageSource`. For the solid path, take the same `read_lock` used by `read_page`, compute the declared predecessor sum from archive member metadata before decoding, return `Ok(None)` above the cap, and read page 0 with the bounded total output budget. Non-solid calls delegate to `read_page(0)`.

Change `extract_metadata_cbr` to open `CbrPageSource` with `None`, call `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, and place the resulting `Option<Vec<u8>>` in `cover_bytes`.

Update doc comments in `comic.rs` and `rust/src/api/epub.rs` with the actual policy: non-solid archives read only page 0; solid archives read page 0 only within the 4 MiB predecessor bound; larger solid predecessors defer the cover to open-time backfill.

- [ ] **Step 4: Run the Rust tests and verify they pass**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] **Step 5: Format and commit Rust production plus tracked integration tests**

Run: `cargo fmt --manifest-path rust/Cargo.toml`

```bash
git add rust/src/epub/comic.rs rust/src/api/epub.rs rust/tests/comic_fixtures.rs
git commit -m "feat(comic): bound CBR scan cover reads"
```

---

### Task 2: Classify CBR metadata failures separately and verify worker outcomes

**Files:**
- Modify: `lib/services/epub/rust_epub_engine.dart` (`_extractCbrMetadata`, new `isRustCorruptCbrMetadataFailure`, doc comments; do not change `isRustCorruptCbrFailure`)
- Modify: `lib/services/library_service.dart` (`setCoverIfMissing` comment only)
- Test: `test/epub_engine/non_epub_metadata_test.dart` (committed for this work)
- Test: `test/epub_engine/cbr_scan_cover_test.dart` (new, committed for this work)

**Interfaces:**
- Consumes: `rust.extractMetadataCbr(path: path)`, which now returns a cover when allowed and throws stable Rust prefixes on failure.
- Produces: `isRustCorruptCbrMetadataFailure(Object error) -> bool`. It returns false for an existing `FormatException`; otherwise true when `isRustCorruptCbrFailure(error)` is true or the message contains `INVALID_ARCHIVE`, `PASSWORD_REQUIRED`, `LIMIT_ARCHIVE`, `LIMIT_METADATA`, `LIMIT_PAGE`, or `LIMIT_WORKSPACE`. It does not match `COMIC_ERROR`, `NOT_FOUND`, `Cannot open CBR`, or `LIMIT_STORAGE`.
- Produces: `_extractCbrMetadata(String path) -> Future<ParsedMetadata>` that converts `isRustCorruptCbrMetadataFailure(e)` errors to `FormatException` and rethrows all others unchanged.

- [ ] **Step 1: Add failing Dart tests**

In `test/epub_engine/non_epub_metadata_test.dart`, update the CBR metadata test to expect the downscaled first page as cover:

```dart
final actual = await const RustEpubEngine().extractMetadata(_cbrFixture);
expect(actual.title, 'mini');
expect(actual.coverBytes, isNotNull);

final raw = await rust.extractMetadataCbr(path: _cbrFixture);
final parsed = await rust.parseCbr(path: _cbrFixture);
expect(raw.coverBytes, orderedEquals(parsed.pages.first.imageBytes));
expect(actual.coverBytes, orderedEquals(prepareCover(raw.coverBytes)!));
```

Add a real page-payload corruption test, not a fabricated helper string:

```dart
final bytes = File(_cbrFixture).readAsBytesSync();
final pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
var last = -1;
for (var i = 0; i + pngSignature.length <= bytes.length; i++) {
  if (List.generate(8, (j) => bytes[i + j]).toString() ==
      pngSignature.toString()) {
    last = i;
  }
}
bytes[last + 32] ^= 0xFF;
final corrupt = File('${tmp.path}/corrupt-page.cbr')
  ..writeAsBytesSync(bytes);
await expectLater(
  const RustEpubEngine().extractMetadata(corrupt.path),
  throwsA(isA<FormatException>()),
);
```

Also assert the classification split directly:

```dart
const readFailure = 'INVALID_ARCHIVE: reading page page1.png: checksum mismatch';
expect(isRustCorruptCbrFailure(readFailure), isFalse);
expect(isRustCorruptCbrMetadataFailure(readFailure), isTrue);
expect(isRustCorruptCbrMetadataFailure('COMIC_ERROR: Cannot open CBR: Permission denied'), isFalse);
expect(isRustCorruptCbrMetadataFailure('LIMIT_STORAGE: reading page: disk full'), isFalse);
```

Create `test/epub_engine/cbr_scan_cover_test.dart` with a fake `PathProviderPlatform`, in-memory `AppDatabase.forTesting`, `SharedPreferences.setMockInitialValues({})`, and a `LibraryService` helper that listens for `MetadataStatusType.completed` before importing.

Test 1, normal scan cover:

```dart
final cbr = File('${tmp.path}/Saga #054.cbr')
  ..writeAsBytesSync(File('test/fixtures/epub/mini.cbr').readAsBytesSync());
final book = await service.importFileFast(cbr.path);
await waitForNextMetadataCompleted();
expect(book!.metadataComplete, isTrue);
expect(book.coverPath, isNotNull);
expect(File(book.coverPath!).existsSync(), isTrue);
```

Test 2, permanent corruption:

```dart
// Write the same mid-payload-corrupted mini.cbr bytes used above.
final book = await service.importFileFast(corrupt.path);
await waitForNextMetadataCompleted();
expect(book!.metadataComplete, isTrue);
expect(book.coverPath, isNull);
```

Test 3, retryable real I/O failure on Unix when permissions are enforced:

```dart
// Copy mini.cbr, chmod 000, then import.
final locked = File('${tmp.path}/locked.cbr')
  ..writeAsBytesSync(File('test/fixtures/epub/mini.cbr').readAsBytesSync());
await Process.run('chmod', ['000', locked.path]);
// Skip this test if File(locked.path).openSync() still succeeds (root).
final book = await service.importFileFast(locked.path);
await waitForNextMetadataCompleted();
expect(book!.metadataComplete, isFalse);
expect(book.coverPath, isNull);
await Process.run('chmod', ['644', locked.path]);
service.resumeMetadataExtraction();
await waitForNextMetadataCompleted();
expect(book.metadataComplete, isTrue);
expect(book.coverPath, isNotNull);
expect(File(book.coverPath!).existsSync(), isTrue);
```

- [ ] **Step 2: Run the Dart tests and verify they fail**

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart`

Expected: The corrupt payload and permission cases FAIL. The corrupt payload is rethrown as a raw string instead of `FormatException`, and the permission failure is currently reported as `INVALID_ARCHIVE` unless Task 1 was applied. With Task 1 applied, the permission case should already stay retryable and only the corrupt-payload classification should be red.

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

Make `_extractCbrMetadata` mirror `_extractCbzMetadata` but call `isRustCorruptCbrMetadataFailure(e)` in its catch block. Do not modify `_parseComic` or `isRustCorruptCbrFailure`. Update the Dart comments that still describe CBR covers as always deferred: CBR covers are extracted when page 0 is within the scan bound, and solid archives above the bound or older imports fall back to open-time backfill.

Update the `LibraryService.setCoverIfMissing` comment to describe it as the fallback for missing covers, including deferred large solid CBRs and older CBR imports.

- [ ] **Step 4: Run the focused tests and analyzer**

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart`

Expected: PASS.

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart`

Expected: No issues.

- [ ] **Step 5: Commit Dart production plus metadata regression tests**

```bash
git add lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart \
  test/epub_engine/non_epub_metadata_test.dart \
  test/epub_engine/cbr_scan_cover_test.dart
git commit -m "fix(metadata): classify CBR scan cover failures"
```

---

### Task 3: Protect opening an old CBR with no cover through the controller fallback

**Files:**
- Test: `test/comic_controller_cbr_cover_test.dart` (new, committed for this work)

**Interfaces:**
- Consumes: `ComicReaderController.loadComicPages()`, `LibraryService.setCoverIfMissing`, `LibraryService.debugAttachDatabase`, `LibraryService.debugAddAll`, and a fake `PathProviderPlatform` for the documents cover directory.
- Produces: no production changes. This test proves that opening a real CBR whose library row has `coverPath == null` causes `_backfillComicCover` to save page 0 as the cover.

- [ ] **Step 1: Write the controller fallback test**

Create `test/comic_controller_cbr_cover_test.dart` with an in-memory database, fake path provider, `SharedPreferences.setMockInitialValues({})`, and `RustLib.init()`. Copy `test/fixtures/epub/mini.cbr` into the temp documents area. Create a `Book` with `format: BookFormat.cbr`, `path: copy.path`, `metadataComplete: true`, and `coverPath: null`; insert it into the database and call `library.debugAddAll([book])`. Then:

```dart
final ctrl = ComicReaderController(
  book: book,
  settings: ReaderSettings(),
  library: library,
);
await ctrl.loadComicPages();
expect(ctrl.comicError, isNull);

final completer = Completer<void>();
void onChange() {
  if (library.bookById(book.id)?.coverPath != null && !completer.isCompleted) {
    completer.complete();
  }
}
library.addListener(onChange);
onChange();
await completer.future.timeout(const Duration(seconds: 10));

expect(book.coverPath, isNotNull);
expect(File(book.coverPath!).existsSync(), isTrue);
ctrl.dispose();
```

Start the listener before calling `loadComicPages` so the unawaited backfill cannot finish before the test subscribes.

- [ ] **Step 2: Run the fallback test**

Run: `flutter test test/comic_controller_cbr_cover_test.dart`

Expected: PASS after Tasks 1 and 2. This protects the open-time fallback even when scan defers a solid CBR cover or an older library row already lacks one.

- [ ] **Step 3: Commit the controller regression test**

```bash
git add test/comic_controller_cbr_cover_test.dart
git commit -m "test(comic): cover old CBRs when opened"
```

---

## Final Verification

- [ ] Run Rust tests:

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] Run Dart tests:

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart test/comic_controller_cbr_cover_test.dart test/comic_controller_test.dart test/library_service_test.dart`

Expected: PASS.

- [ ] Run analyzer on touched Dart files and tests:

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart test/comic_controller_cbr_cover_test.dart`

Expected: No issues.

- [ ] Confirm no generated FFI files changed:

Run: `git status --short`

Expected: Only intended production files and focused tests are modified. No `frb_generated` diff.
