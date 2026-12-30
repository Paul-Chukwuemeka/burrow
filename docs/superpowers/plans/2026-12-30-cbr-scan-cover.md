# CBR Scan Cover Extraction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make CBR metadata extraction during scan read the first natural-sorted page and return it as the cover, using the existing `rars` CBR page index.

**Architecture:** `rust/src/epub/comic.rs::extract_metadata_cbr` will open the existing `CbrPageSource` with no scratch directory, read page index 0, and put its raw bytes in `MetadataDto.cover_bytes` alongside the filename-derived title and series. The Dart metadata mapper already downscales `cover_bytes` through `prepareCoverAsync`, and `LibraryService._extractMetadataInto` already saves it. Dart's CBR metadata adapter will classify permanent archive failures as `FormatException`, matching CBZ, so corrupt CBRs do not retry metadata forever.

**Tech Stack:** Rust, `rars` 0.10.2, flutter_rust_bridge, Dart/Flutter, `flutter_test`, Drift.

**Spec:** The user request is "with the current cbr engine can we extract first page for cover during scan" and "research and plan". The research below is the design record for this plan.

## Research Findings

- Scan imports call `LibraryService._extractMetadataInto`, which calls `EpubEngine.extractMetadata`.
- `RustEpubEngine._extractCbrMetadata` calls the existing FFI `extractMetadataCbr`.
- `comic::extract_metadata_cbr` currently returns only the filename title and series. Its comment still names the retired Dart `rar` plugin, which can only extract whole archives.
- The current `rars` engine already exposes `CbrPageSource::open`, which indexes image entries and natural-sorts them, and `read_page(0)`, which reads the first page bytes on demand. `parse_cbr` already uses the same first page as its cover.
- `EpubDtoMapper.toParsedMetadata` already downscales `MetadataDto.cover_bytes` off the UI isolate. `LibraryService._extractMetadataInto` saves a non-empty cover returned by metadata extraction.
- `ComicReaderController._backfillComicCover` already fills a missing comic cover from page 0 when the comic is opened. That remains the fallback for old library rows imported before this change.
- No FFI signature changes are needed, so no `flutter_rust_bridge` regeneration is required.
- The CBR reader page path emits `CbrPageSource` errors such as `INVALID_ARCHIVE`, `PASSWORD_REQUIRED`, `LIMIT_ARCHIVE`, `LIMIT_METADATA`, `LIMIT_PAGE`, and `LIMIT_WORKSPACE`. The current `isRustCorruptCbrFailure` helper only covers `parse_cbr` error strings.

## Global Constraints

- Do not add packages.
- Do not change FFI signatures or generated `frb_generated` files.
- Do not parse or extract every CBR page during metadata extraction. Read only the archive index and page 0.
- Keep cover downscaling in Dart through `EpubDtoMapper`; Rust returns raw first-page bytes.
- Keep reader behavior unchanged. The existing open-time cover backfill remains as fallback.
- Keep natural-sort order identical to `parse_cbr` and CBZ metadata: index 0 is the first image entry after natural sorting, not the first archive entry.
- Tests under `test/` are never staged or committed in this repo. Commit production code only.

## Review Focus

- A CBR whose archive order puts `page10.png` before `page1.png` must use `page1.png` as the cover, not the archive-order first entry. Covered by Rust metadata tests and the Dart metadata test.
- A solid CBR whose natural-first page follows another member must still return the correct cover through the existing direct-read predecessor decoding. Covered by a solid-archive Rust test.
- Corrupt, encrypted, over-limit, or image-free CBRs must surface as `FormatException` from metadata extraction so the metadata worker marks them complete and stops retrying. Covered by Rust error tests and Dart error-classification tests.
- A missing file or transient IO failure must remain retryable, not become `FormatException`. Covered by helper assertions and the Dart engine test.
- CBR books already in a library with no cover must still receive a cover on open through `setCoverIfMissing`. Covered by a LibraryService cover-backfill test.

---

### Task 1: Return the first page as CBR metadata cover in Rust

**Files:**
- Modify: `rust/src/epub/comic.rs:1141-1157` (`extract_metadata_cbr` and its doc comment)
- Modify: `rust/src/api/epub.rs:227-234` (FFI doc comment)
- Test (not committed): `test/epub_engine/non_epub_metadata_test.dart`
- Rust inline tests: `rust/src/epub/comic.rs` test module

**Interfaces:**
- Consumes: `CbrPageSource::open(path: &str, scratch_dir: Option<&str>) -> Result<Self, String>` and `CbrPageSource::read_page(&self, index: usize) -> Result<Vec<u8>, String>`.
- Produces: `extract_metadata_cbr(path: &str) -> Result<MetadataDto, String>` with `cover_bytes: Some(raw_page_0_bytes)` for a readable CBR. It still returns filename-derived `title`, `series_name`, and `series_index`, and it strips the `NOT_FOUND: ` prefix like CBZ metadata.

- [ ] **Step 1: Add failing Rust tests in `rust/src/epub/comic.rs`**

In the existing `#[cfg(test)] mod tests`, add:

```rust
#[test]
fn cbr_metadata_reads_first_natural_sorted_page_as_cover() {
    let path = format!("{}/../test/fixtures/epub/mini.cbr", env!("CARGO_MANIFEST_DIR"));
    let metadata = extract_metadata_cbr(&path).expect("CBR metadata");
    let parsed = parse_cbr(&path).expect("CBR parses");
    assert_eq!(metadata.title, "mini");
    assert_eq!(
        metadata.cover_bytes.as_deref(),
        Some(parsed.pages[0].image_bytes.as_slice())
    );
}

#[test]
fn cbr_metadata_reads_cover_from_solid_archive() {
    let page10 = png_bytes(6, 8);
    let page1 = png_bytes(4, 4);
    let path = write_test_cbr(
        &[("page10.png", &page10), ("page1.png", &page1)],
        true,
    );
    let metadata = extract_metadata_cbr(&path).expect("solid CBR metadata");
    assert_eq!(metadata.cover_bytes.as_deref(), Some(page1.as_slice()));
    std::fs::remove_file(&path).ok();
}

#[test]
fn cbr_metadata_rejects_garbage_and_no_images() {
    let dir = std::env::temp_dir();
    let garbage = dir.join("burrow_cbr_meta_garbage_test.cbr");
    std::fs::write(&garbage, [1u8, 2, 3, 4, 5]).unwrap();
    assert!(extract_metadata_cbr(garbage.to_str().unwrap())
        .unwrap_err()
        .contains("Not a valid CBR/RAR archive"));
    std::fs::remove_file(&garbage).ok();

    let path = write_test_cbr(&[("notes.txt", b"Not a page.\n")], false);
    assert_eq!(
        extract_metadata_cbr(&path).unwrap_err(),
        "No images found in comic archive"
    );
    std::fs::remove_file(&path).ok();
}
```

Extend the existing `write_test_cbr(entries: &[(&str, &[u8])])` helper in that test module to `write_test_cbr(entries: &[(&str, &[u8])], solid: bool)` and call `rars::Builder::new(rars::ArchiveVersion::Rar50).solid(solid)`. Update the two existing call sites to pass `false`. The solid test adds `page10.png` first and `page1.png` second, so it proves the natural-sorted page was chosen and predecessor decoding still returns the correct bytes.

- [ ] **Step 2: Run the Rust metadata tests and verify they fail**

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests::cbr_metadata`

Expected: FAIL because `cover_bytes` is `None` today.

- [ ] **Step 3: Implement `extract_metadata_cbr` in `rust/src/epub/comic.rs`**

Change the function to mirror `extract_metadata_cbz` using `CbrPageSource`:

```rust
pub fn extract_metadata_cbr(path: &str) -> Result<MetadataDto, String> {
    let source = CbrPageSource::open(path, None)
        .map_err(|e| e.strip_prefix("NOT_FOUND: ").unwrap_or(&e).to_string())?;
    let cover_bytes = source.read_page(0)?;
    let (series_name, series_index) = filename::parse_comic_series(path);
    Ok(MetadataDto {
        title: filename::title_from_filename(path),
        series_name,
        series_index,
        cover_bytes: Some(cover_bytes),
        ..Default::default()
    })
}
```

Update the doc comment in `rust/src/epub/comic.rs` and the FFI doc in `rust/src/api/epub.rs`: metadata extraction opens the CBR index and reads only the first natural-sorted page as the cover.

- [ ] **Step 4: Run the Rust tests and verify they pass**

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] **Step 5: Update the Dart metadata test and run it**

In `test/epub_engine/non_epub_metadata_test.dart`, replace `Rust CBR metadata defers the cover` with `Rust CBR metadata carries the first page as cover`:

```dart
expect(actual.title, 'mini');
expect(actual.coverBytes, isNotNull);

final raw = await rust.extractMetadataCbr(path: path);
expect(raw.title, 'mini');
expect(raw.seriesName, isNull);
final parsed = await rust.parseCbr(path: path);
expect(raw.coverBytes, orderedEquals(parsed.pages.first.imageBytes));
expect(actual.coverBytes, orderedEquals(prepareCover(raw.coverBytes)!));
```

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart`

Expected: PASS.

- [ ] **Step 6: Format and commit production code only**

Run: `cargo fmt --manifest-path rust/Cargo.toml`

```bash
git add rust/src/epub/comic.rs rust/src/api/epub.rs
git commit -m "feat(comic): extract CBR cover during metadata scan"
```

Leave `test/epub_engine/non_epub_metadata_test.dart` unstaged.

---

### Task 2: Classify CBR metadata failures and verify the scan path

**Files:**
- Modify: `lib/services/epub/rust_epub_engine.dart` (`_extractCbrMetadata` and `isRustCorruptCbrFailure` docs and body)
- Modify: `lib/services/library_service.dart` (`setCoverIfMissing` comment only)
- Test (not committed): `test/epub_engine/non_epub_metadata_test.dart`
- Test (not committed): `test/epub_engine/cbr_scan_cover_test.dart`
- Test (not committed): `test/library_service_test.dart`

**Interfaces:**
- Consumes: `rust.extractMetadataCbr(path: path)` which now throws `CbrPageSource` error strings for unreadable archives.
- Produces: `_extractCbrMetadata(String path) -> Future<ParsedMetadata>` that converts permanent CBR archive failures into `FormatException` and rethrows transient failures unchanged. `isRustCorruptCbrFailure(Object error) -> bool` covers both `parse_cbr` messages and `CbrPageSource` messages.

- [ ] **Step 1: Add failing Dart tests**

In `test/epub_engine/non_epub_metadata_test.dart`, add a CBR metadata error test:

```dart
final garbage = File('${tmp.path}/garbage.cbr')
  ..writeAsBytesSync([1, 2, 3, 4, 5]);
await expectLater(
  const RustEpubEngine().extractMetadata(garbage.path),
  throwsA(isA<FormatException>()),
);
expect(isRustCorruptCbrFailure('PASSWORD_REQUIRED: page 1 is encrypted'), isTrue);
expect(isRustCorruptCbrFailure('LIMIT_PAGE: page is too large'), isTrue);
expect(isRustCorruptCbrFailure('INVALID_ARCHIVE: cannot read page'), isTrue);
expect(isRustCorruptCbrFailure('Cannot open CBR: permission denied'), isFalse);
expect(isRustCorruptCbrFailure('file not found'), isFalse);
```

Create `test/epub_engine/cbr_scan_cover_test.dart` with a fake `PathProviderPlatform` pointing at a temp directory, an in-memory `AppDatabase.forTesting`, and a `LibraryService`:

```dart
final temp = Directory.systemTemp.createTempSync('burrow_cbr_scan_cover');
final cbr = File('${temp.path}/Saga #054.cbr')
  ..writeAsBytesSync(File('test/fixtures/epub/mini.cbr').readAsBytesSync());
final db = AppDatabase.forTesting(NativeDatabase.memory());
final service = LibraryService()..debugAttachDatabase(db);
final done = service.metadataStatus.firstWhere(
  (status) => status.type == MetadataStatusType.completed,
);
final book = await service.importFileFast(cbr.path);
await done.timeout(const Duration(seconds: 30));
expect(book!.metadataComplete, isTrue);
expect(book.coverPath, isNotNull);
expect(File(book.coverPath!).existsSync(), isTrue);
```

In `test/library_service_test.dart`, add a test that `setCoverIfMissing` writes a cover when `coverPath` is null, using the same fake path provider setup and in-memory database.

- [ ] **Step 2: Run the new Dart tests and verify the error case fails**

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart test/library_service_test.dart`

Expected: The corrupt CBR metadata test FAILS because `_extractCbrMetadata` rethrows a string instead of `FormatException`. The scan cover test should already pass after Task 1.

- [ ] **Step 3: Implement Dart error classification in `lib/services/epub/rust_epub_engine.dart`**

Give `_extractCbrMetadata` the same structure as `_extractCbzMetadata`:

```dart
try {
  final metadata = await rust.extractMetadataCbr(path: path);
  return await EpubDtoMapper.toParsedMetadata(
    metadata,
    fallbackTitle: titleFromFilename(path),
  );
} on FormatException {
  rethrow;
} catch (e) {
  if (isRustCorruptCbrFailure(e)) {
    throw FormatException(e.toString());
  }
  rethrow;
}
```

Extend `isRustCorruptCbrFailure` to also return true for messages containing:

```dart
message.contains('INVALID_ARCHIVE') ||
message.contains('PASSWORD_REQUIRED') ||
message.contains('LIMIT_ARCHIVE') ||
message.contains('LIMIT_METADATA') ||
message.contains('LIMIT_PAGE') ||
message.contains('LIMIT_WORKSPACE')
```

Leave `NOT_FOUND`, `Cannot open CBR`, `LIMIT_STORAGE`, and `COMIC_ERROR` transient.

Update the comments in `rust_epub_engine.dart` that still say CBR covers are deferred. Update `LibraryService.setCoverIfMissing`'s comment so CBR is described as a fallback for books without a stored cover, not as the normal path.

- [ ] **Step 4: Run the focused tests and lint**

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart test/epub_engine/cbr_scan_cover_test.dart test/library_service_test.dart`

Expected: PASS.

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart`

Expected: No issues.

- [ ] **Step 5: Commit production code only**

```bash
git add lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart
git commit -m "fix(metadata): classify CBR cover scan failures"
```

Leave all `test/` files unstaged.
