# CBR Scan Cover Extraction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make CBR metadata extraction during scan return the first natural-sorted page as the cover when that read is cheap and bounded, while preserving retryable I/O failures and deferring expensive or over-budget solid-archive covers to the existing open-time fallback.

**Architecture:** `rust/src/epub/comic.rs::extract_metadata_cbr` opens a metadata-specific `CbrPageSource::open_for_metadata` wrapper and asks `read_cover_for_scan` for page index 0. Non-solid archives read page 0 directly. Solid archives read page 0 only when the declared decoded bytes before that member are at most `MAX_SOLID_COVER_PREDECESSOR_BYTES` (4 MiB); above that bound, or when the bounded read itself hits an `rars` resource limit, scan returns no cover and the existing open-time backfill fills it later. `CbrPageSource::open` stays unchanged for reader callers. Metadata-only error mapping keeps I/O and source-change failures under a transient `COMIC_ERROR` prefix, separate from permanent `INVALID_ARCHIVE` failures. Dart uses `isRustCorruptCbrMetadataFailure` for metadata only, leaving the reader's `isRustCorruptCbrFailure` and the shared Rust reader open mapping unchanged. Tracked Dart checks live outside `test/`, build the release Rust library explicitly, initialize Rust themselves, and run in CI.

**Tech Stack:** Rust, `rars` 0.10.2, flutter_rust_bridge, Dart/Flutter, `flutter_test`, Drift, GitHub Actions.

**Spec:** The user request is "with the current cbr engine can we extract first page for cover during scan", followed by three plan reviews requiring a bounded scan-budget policy, metadata-scoped Rust error mapping, durable tests in allowed paths, test-policy resolution for the obsolete metadata expectation, explicit host-library builds, CI integration, and an end-to-end over-bound solid fallback check. This plan is the revised design record.

## Research Findings

- Scan imports call `LibraryService._extractMetadataInto`, which calls `EpubEngine.extractMetadata`.
- `RustEpubEngine._extractCbrMetadata` calls the existing FFI `extractMetadataCbr`.
- `comic::extract_metadata_cbr` currently returns only the filename title and series. Its comment still names the retired Dart `rar` plugin, which can only extract whole archives.
- `CbrPageSource::open` indexes image entries and natural-sorts them. `parse_cbr` already uses the same first page as its cover. `CbrPageSource::open` is also used by the reader, so changing its shared error mapping would change reader behavior.
- `CbrPageSource::open` maps every unrecognized `rars` open error to `INVALID_ARCHIVE: Not a valid CBR/RAR archive: ...`, including `rars::ErrorKind::Io` and `SourceChanged`. Metadata needs a separate open path that preserves those as transient without changing reader behavior.
- `CbrPageSource::read_page` decodes solid predecessors with the total-output limit removed. Reading page 0 from a solid CBR can decode many earlier members if the natural-first page is late in archive order. Scan needs a declared-size gate before reading.
- A bounded solid read can still fail with `rars::ErrorKind::ResourceLimit` because of scan-specific output/workspace/filter limits while the reader could open the same archive under its own settings. Those scan-budget failures must return `Ok(None)` and defer to open-time backfill, not become permanent metadata failures.
- `rars::Archive::read_member_at_with_options` returns `Result<Option<Vec<u8>>, rars::Error>`. `Ok(None)` means the selected index was missing, a directory, or a redirection, so the scan outcome helper must accept `Option` and turn `Ok(None)` into a permanent entry-missing error rather than silently treating it as success.
- `test/epub_engine/non_epub_metadata_test.dart` currently asserts that both the Dart and raw Rust CBR covers are null. That expectation becomes obsolete and must be updated and verified in the same work.
- `test/flutter_test_config.dart` only wraps the `test/` tree and only runs `cargo build --release` when the host library is missing. Checks under `tool/` do not get that hook, and even under `test/` an old binary can remain after Rust changes. Every Dart verification path must build the host release library explicitly first.
- `test/flutter_test_config.dart` also clears `blockLibraryForOnboardingTest`. A `tool/` checks file must do that itself, along with `RustLib.init()`.
- Rust FFI failures reach Dart through `flutter_rust_bridge` as `AnyhowException(message)`, whose `toString()` is `AnyhowException(<Rust message>)`. Classification must unwrap that single known wrapper before checking the real error prefix. Searching the whole message would mistake a permanent token in a filename inside a transient error for a permanent failure.
- `EpubDtoMapper.toParsedMetadata` already downscales `MetadataDto.cover_bytes` off the UI isolate. `LibraryService._extractMetadataInto` saves a non-empty cover returned by metadata extraction.
- `ComicReaderController._backfillComicCover` fills a missing comic cover from page 0 when the comic is opened. That remains the fallback for old library rows and for solid CBRs whose scan cover is deferred.
- CI has `.github/workflows/rust.yml` (Rust checks on relevant pushes and PRs) and `.github/workflows/release.yml` (Rust and Dart checks on tags/manual dispatch). The release workflow currently runs only `flutter test test/tool`. README lists local useful checks.
- `rust/examples/build_cbr_fixture.rs` rewrites `test/fixtures/epub/mini.cbr`; a separate example is needed for the new fixture so existing bytes are never touched.
- No FFI signature changes are needed, so no `flutter_rust_bridge` regeneration is required.

## Global Constraints

- Do not add packages.
- Do not change FFI signatures or generated `frb_generated` files.
- Do not change `CbrPageSource::open` behavior or `isRustCorruptCbrFailure`. The new transient open mapping is exposed only through `CbrPageSource::open_for_metadata`, used by `extract_metadata_cbr`.
- Do not extract every CBR page during metadata extraction. Non-solid archives read only page 0.
- For solid archives, scan reads page 0 only when the declared decoded size of all preceding non-directory, non-redirection members is at most `MAX_SOLID_COVER_PREDECESSOR_BYTES = 4 * 1024 * 1024`.
- If the predecessor declared size is above that bound, or the bounded page-0 read returns an `rars` `ResourceLimit` error, the scan outcome returns `Ok(None)`. Metadata stores no cover and open-time backfill fills it later. This is the explicit tradeoff: some solid CBRs show a placeholder in the library until opened.
- `Ok(None)` from `read_member_at_with_options` for the selected cover member becomes a permanent `INVALID_ARCHIVE: ... entry not found` error, because an indexed image member must be readable by index.
- Keep cover downscaling in Dart through `EpubDtoMapper`; Rust returns raw first-page bytes when a scan cover is available.
- Keep natural-sort order identical to `parse_cbr` and CBZ metadata: index 0 is the first image entry after natural sorting, not the first archive entry.
- Preserve transient CBR metadata open/read failures as retryable. Only permanent archive conditions become `FormatException` in metadata extraction. Classify by the actual Rust error prefix after unwrapping `AnyhowException(...)`, never by searching the whole message. Known transient prefixes, including the unprefixed-origin `Cannot open CBR:` message from the initial filesystem check, win before any legacy fallback. Legacy phrase matching is limited to recognized message beginnings, so filenames containing tokens such as `INVALID_ARCHIVE` or `Not a valid CBR` cannot flip a transient failure.
- Test commit policy: new Dart checks go in the allowed tracked location `tool/cbr_scan_cover_checks.dart`, outside `test/` and not ending in `_test.dart`. The repository owner explicitly approved a narrow exception on 2026-12-30, limited to updating and committing `test/epub_engine/non_epub_metadata_test.dart` so its obsolete CBR cover assertions stay correct. Do not stage any other `test/` file or `_test.dart` file.
- Commit audit: record `BASE=$(git rev-parse HEAD)` before Task 1. Before every task commit, inspect `git diff --cached --name-status` and confirm it matches the exact file list for that task. After all tasks, inspect `git log --oneline "$BASE"..HEAD` and `git diff --name-status "$BASE"..HEAD` so committed files, not just working-tree status, are verified.
- Host library freshness: every Dart verification command in this plan builds `rust/target/release` explicitly with `cargo build --manifest-path rust/Cargo.toml --release` before `flutter test`. The checks file calls `TestWidgetsFlutterBinding.ensureInitialized()`, sets `blockLibraryForOnboardingTest = false`, and awaits `RustLib.init()` before running checks.
- Automated durability: add the new tracked checks and the updated metadata test to a new GitHub Actions workflow `.github/workflows/cbr-checks.yml` that runs on all pull requests and pushes to `main` with no path filters, so changes to `EpubDtoMapper`, cover preparation, or any other dependency cannot skip it. Also update the release verification job in `.github/workflows/release.yml`. Update README useful checks to include the explicit host build and the tool checks file.
- Fixture generation must use the explicit manifest path from the repository root. Add a separate generator for the new fixture and do not modify or regenerate `test/fixtures/epub/mini.cbr`.
- Solidity and permission checks run on Unix. Skip the permission-denied assertion when the check process can still read a `000` file, such as when running as root.

## Review Focus

- A CBR whose archive order puts `page10.png` before `page1.png` must use `page1.png` as the cover, not the archive-order first entry. Covered by Rust metadata tests and the Dart normal-scan check.
- A solid CBR with substantial predecessors must not make scan decode the whole archive. Up to the 4 MiB predecessor bound it returns the correct cover; above the bound it returns no cover and open-time backfill fills it. Covered by solid Rust tests and the over-bound solid scan-plus-open check.
- A real bounded archive read that hits a `rars` resource limit must return `Ok(None)` and not become a permanent `FormatException`. Covered by inline Rust tests that use a real solid RAR archive and deliberately tiny total-output budget to confirm `rars` returns `ResourceLimit`, then confirm the scan helper returns `Ok(None)`.
- A real read-limit outcome helper test also covers `Ok(None)` from the selected member, ensuring it becomes a permanent entry-not-found error rather than a deferred cover.
- A real archive-open I/O failure after the filesystem check, such as `chmod 000` on a readable-by-stat file, must produce a transient error through the metadata-only open path. The metadata worker must keep the book incomplete and retry successfully after permissions are restored. Covered by a Rust `open_for_metadata` test and a Dart worker retry check.
- A real page-read failure whose message lacks `Not a valid CBR`, by corrupting the stored page payload, must become `FormatException` and mark the worker's book complete without retrying forever. Covered by a Rust error test and a Dart worker permanent-failure check.
- Reader behavior must stay unchanged: `CbrPageSource::open` keeps its old mapping, and `isRustCorruptCbrFailure` still returns false for a CbrPageSource `INVALID_ARCHIVE` read message while the metadata helper returns true. Covered by scoped-method assertions and helper tests.
- A transient error whose filename contains a permanent-looking token must remain transient both raw and wrapped in `AnyhowException(...)`. For example, `LIMIT_STORAGE: reading page INVALID_ARCHIVE.png: disk full` and its `AnyhowException(...)` form must return false, while `AnyhowException(INVALID_ARCHIVE: reading page COMIC_ERROR.png: corrupt)` must return true. Covered by direct classifier checks.
- An unprefixed `Cannot open CBR: ...` transient message with `Not a valid CBR` in the path must return false in raw and wrapped forms. Legacy permanent phrases match only at the start of the message, not anywhere in the text. Covered by direct classifier checks.
- The existing `test/epub_engine/non_epub_metadata_test.dart` expectations must reflect the new non-null CBR cover and pass in local verification and CI.
- An existing CBR library row with no cover, including one whose scan cover was deferred by the over-bound solid policy, must get a cover when opened through `ComicReaderController.loadComicPages`. Covered by an end-to-end controller check using the over-bound solid fixture with the listener attached before the call.
- All new Dart checks must run automatically in CI and must build the host Rust library explicitly before running, so a stale or missing native binary cannot mask results.

---

### Task 1: Add metadata-only CBR open mapping, bounded scan cover reads, and independent fixture generation

Before editing, record the current commit for the final audit: `BASE=$(git rev-parse HEAD)`.

**Files:**
- Modify: `rust/src/epub/comic.rs` (`CbrPageSource`, new metadata-only open wrapper, `read_cover_for_scan`, bounded solid read helper, scan-budget outcome helper, new constant, `extract_metadata_cbr`, doc comments, inline Rust unit tests)
- Modify: `rust/src/api/epub.rs:227-234` (FFI doc comment)
- Add: `rust/examples/build_cbr_over_bound_fixture.rs` (separate generator; do not modify `build_cbr_fixture.rs`)
- Add: `rust/tests/fixtures/cbr_over_bound_solid.cbr` (checked-in deterministic fixture)
- Test: `rust/tests/comic_fixtures.rs` (tracked integration tests)

**Interfaces:**
- Consumes: existing `CbrPageSource::open(path, scratch_dir)` internals and `rars::Archive::members()` metadata.
- Produces: `pub const MAX_SOLID_COVER_PREDECESSOR_BYTES: u64 = 4 * 1024 * 1024`.
- Produces: `pub fn CbrPageSource::open_for_metadata(path: &str) -> Result<Self, String>`. It uses the same index/limit logic as `CbrPageSource::open` with no scratch directory, but maps `rars::ErrorKind::Io` and `SourceChanged` during archive open to `COMIC_ERROR: Cannot open CBR: {e}`. `CbrPageSource::open` keeps its existing mapping unchanged.
- Produces: `pub fn read_cover_for_scan(&self, max_solid_predecessor_bytes: u64) -> Result<Option<Vec<u8>>, String>`.
  - Non-solid archive: returns `Ok(Some(page_0_bytes))` through `read_page(0)`.
  - Solid archive: sums `unpacked_size` for non-directory, non-redirection members whose archive index is less than page 0's `member_index`. If that sum exceeds `max_solid_predecessor_bytes`, returns `Ok(None)` without decoding. Otherwise reads page 0 with `with_max_total_output_bytes(predecessor_sum + page_0.unpacked_size)` through `read_solid_cover_with_total_limit`.
- Produces: private `read_solid_cover_with_total_limit(&self, page: &CbrPageEntry, total_output_limit: u64) -> Result<Option<Vec<u8>>, String>` which takes the same `read_lock` as `read_page`, calls `archive.read_member_at_with_options(page.member_index, options)`, and passes the `Result<Option<Vec<u8>>, rars::Error>` to `scan_cover_read_outcome`.
- Produces: `fn scan_cover_read_outcome(result: Result<Option<Vec<u8>>, rars::Error>, context: &str) -> Result<Option<Vec<u8>>, String>`:
  - `Ok(Some(bytes)) => Ok(Some(bytes))`.
  - `Ok(None) => Err(format!("INVALID_ARCHIVE: {context}: entry not found"))`.
  - `Err(error) if error.kind() == rars::ErrorKind::ResourceLimit => Ok(None)`.
  - `Err(error) => Err(map_rars_error(&error, context))`.
- Produces: `extract_metadata_cbr(path: &str) -> Result<MetadataDto, String>` using `CbrPageSource::open_for_metadata(path)` and `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, with filename-derived `title`, `series_name`, and `series_index`. It strips the `NOT_FOUND: ` prefix like CBZ metadata. `cover_bytes` is `Some` only when `read_cover_for_scan` returns `Some`.

- [ ] **Step 1: Add an independent deterministic over-bound solid fixture generator**

Create `rust/examples/build_cbr_over_bound_fixture.rs` alongside the existing generator. It writes only `rust/tests/fixtures/cbr_over_bound_solid.cbr`; leave `rust/examples/build_cbr_fixture.rs` and `test/fixtures/epub/mini.cbr` untouched. The fixture is a RAR5 `solid(true)` archive with two members in archive order:

```rust
("page10.png", vec![0u8; (4 * 1024 * 1024) + 1]),
("page1.png", png(4, 4, (200, 30, 30))),
```

Compress the large zero-filled member so the checked-in file stays small; do not force stored mode. Use no timestamps so output is deterministic. Run from the repository root:

```sh
cargo run --manifest-path rust/Cargo.toml --example build_cbr_over_bound_fixture
git diff --exit-code test/fixtures/epub/mini.cbr
```

Expected: the new fixture is written, `mini.cbr` has no diff, and the new fixture is small compared with 4 MiB.

- [ ] **Step 2: Add failing Rust unit and integration tests**

In `rust/src/epub/comic.rs`'s `#[cfg(test)] mod tests`, add unit tests for the scan-budget outcome helper and a real read-limit integration test. Use actual `rars` errors for the pure mapper, and build a real small solid RAR archive for the read-limit test:

```rust
#[test]
fn scan_cover_outcome_defers_resource_limits() {
    let total = rars::Error::TotalOutputLimitExceeded {
        limit: 1024,
        required: 2048,
        used: 1024,
    };
    let dictionary = rars::Error::Rar50DictionaryLimitExceeded {
        limit: 1024,
        required: 2048,
    };
    assert_eq!(
        scan_cover_read_outcome(Err(total), "reading page page1.png").unwrap(),
        None
    );
    assert_eq!(
        scan_cover_read_outcome(Err(dictionary), "reading page page1.png").unwrap(),
        None
    );
}

#[test]
fn scan_cover_outcome_treats_missing_member_as_permanent() {
    let err = scan_cover_read_outcome(Ok(None), "reading page page1.png").unwrap_err();
    assert!(err.starts_with("INVALID_ARCHIVE: reading page page1.png"), "{err}");
    assert!(!err.contains("Not a valid CBR"));
}

#[test]
fn scan_cover_outcome_keeps_non_resource_errors() {
    let bad = rars::Error::InvalidHeader("bad page data");
    let err = scan_cover_read_outcome(Err(bad), "reading page page1.png").unwrap_err();
    assert!(err.starts_with("INVALID_ARCHIVE: reading page page1.png"), "{err}");
}

#[test]
fn scan_cover_real_bounded_read_reaches_resource_limit_deferral() {
    // Build a real solid RAR with one stored page, open it as CbrPageSource,
    // and force a total-output budget smaller than the selected member.
    // Assert rars itself reports ErrorKind::ResourceLimit, then assert
    // read_solid_cover_with_total_limit maps that real error to Ok(None).
    ...
}
```

The real read-limit test must call `archive.read_member_at_with_options` with a deliberately tiny budget (for example `1` byte for a larger page) and assert the returned error's `kind()` is `rars::ErrorKind::ResourceLimit`, then call `read_solid_cover_with_total_limit` with the same tiny budget and assert `Ok(None)`. Use a temporary file under `std::env::temp_dir()` and remove it at the end.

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

    let metadata_err = CbrPageSource::open_for_metadata(&locked)
        .err()
        .expect("metadata open fails");
    assert!(
        metadata_err.starts_with("COMIC_ERROR: Cannot open CBR:"),
        "{metadata_err}"
    );
    assert!(!metadata_err.contains("INVALID_ARCHIVE"));

    let reader_err = CbrPageSource::open(&locked, None)
        .err()
        .expect("reader open fails");
    assert!(
        reader_err.starts_with("INVALID_ARCHIVE: Not a valid CBR/RAR archive"),
        "{reader_err}"
    );
    assert!(!reader_err.starts_with("COMIC_ERROR:"));

    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o644)).unwrap();
    std::fs::remove_file(&locked).ok();
}
```

- [ ] **Step 3: Run the Rust tests and verify they fail**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: FAIL because `extract_metadata_cbr` has no bounded cover path, `open_for_metadata` does not exist, and the metadata permission failure starts with `INVALID_ARCHIVE`.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests::scan_cover`

Expected: FAIL because the scan helpers do not exist.

- [ ] **Step 4: Implement the Rust changes in `rust/src/epub/comic.rs`**

Refactor `CbrPageSource::open` internals into a private helper with a flag for metadata-only transient-I/O mapping. `CbrPageSource::open` calls the helper with reader mapping unchanged. Add `CbrPageSource::open_for_metadata(path)` calling the same helper with no scratch directory and metadata transient mapping.

The metadata mapping is only:

```rust
rars::ErrorKind::Io | rars::ErrorKind::SourceChanged => {
    format!("COMIC_ERROR: Cannot open CBR: {e}")
}
```

Keep the existing password, resource-limit, invalid-archive, and fallback arms identical. The reader path keeps mapping unrecognized open errors exactly as today.

Add `MAX_SOLID_COVER_PREDECESSOR_BYTES`, `read_cover_for_scan`, `read_solid_cover_with_total_limit`, and `scan_cover_read_outcome`:

```rust
fn scan_cover_read_outcome(
    result: Result<Option<Vec<u8>>, rars::Error>,
    context: &str,
) -> Result<Option<Vec<u8>>, String> {
    match result {
        Ok(Some(bytes)) => Ok(Some(bytes)),
        Ok(None) => Err(format!("INVALID_ARCHIVE: {context}: entry not found")),
        Err(error) if error.kind() == rars::ErrorKind::ResourceLimit => Ok(None),
        Err(error) => Err(map_rars_error(&error, context)),
    }
}
```

For the solid path, compute the declared predecessor sum from archive member metadata before decoding. Return `Ok(None)` when the predecessor sum exceeds the bound. Otherwise call `read_solid_cover_with_total_limit(page, predecessor_sum + page.unpacked_size)`. Non-solid calls `read_page(0).map(Some)`. Preserve the existing `read_page` output limit behavior for the reader path.

Change `extract_metadata_cbr` to use `CbrPageSource::open_for_metadata`, call `read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?`, and place the resulting `Option<Vec<u8>>` directly in `cover_bytes`.

Update doc comments in `comic.rs` and `rust/src/api/epub.rs` with the actual policy: non-solid archives read only page 0; solid archives read page 0 only within the 4 MiB predecessor bound; larger solid predecessors or scan-budget resource limits defer the cover to open-time backfill.

- [ ] **Step 5: Run the Rust tests and verify they pass**

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] **Step 6: Format and commit Rust production, fixture, generator, and tracked tests**

Run: `cargo fmt --manifest-path rust/Cargo.toml`

```bash
git add rust/src/epub/comic.rs rust/src/api/epub.rs \
  rust/examples/build_cbr_over_bound_fixture.rs \
  rust/tests/comic_fixtures.rs rust/tests/fixtures/cbr_over_bound_solid.cbr
git diff --cached --name-status
# Expected exactly the five files above; nothing under test/ or frb_generated.
git commit -m "feat(comic): bound CBR scan cover reads"
```

---

### Task 2: Add metadata-only Dart classification, update the obsolete test, and add tracked checks

**Files:**
- Modify: `lib/services/epub/rust_epub_engine.dart` (`_extractCbrMetadata`, new `isRustCorruptCbrMetadataFailure`, doc comments; do not change `isRustCorruptCbrFailure`)
- Modify: `lib/services/library_service.dart` (`setCoverIfMissing` comment only)
- Modify: `test/epub_engine/non_epub_metadata_test.dart` (update obsolete CBR cover expectations; narrow test-policy exception)
- Add: `tool/cbr_scan_cover_checks.dart` (tracked Dart verification checks)

**Interfaces:**
- Consumes: `rust.extractMetadataCbr(path: path)`, which now returns a cover when allowed and throws stable Rust prefixes on failure.
- Produces: `isRustCorruptCbrMetadataFailure(Object error) -> bool`. It returns false for an existing `FormatException`. Otherwise it unwraps one `AnyhowException(...)` wrapper when present, then checks the actual string prefix. Permanent prefixes are `INVALID_ARCHIVE:`, `PASSWORD_REQUIRED:`, `LIMIT_ARCHIVE:`, `LIMIT_METADATA:`, `LIMIT_PAGE:`, and `LIMIT_WORKSPACE:`. Transient prefixes are `COMIC_ERROR:`, `LIMIT_STORAGE:`, `NOT_FOUND:`, `CANCELLED:`, and `Cannot open CBR:`. If a message has a known prefix, that prefix decides the result and no substring search runs. Only an unprefixed legacy message falls back to matching the recognized legacy phrases at the beginning of the message, never with `contains`.
- Produces: `_extractCbrMetadata(String path) -> Future<ParsedMetadata>` that converts `isRustCorruptCbrMetadataFailure(e)` errors to `FormatException` and rethrows all others unchanged.

- [ ] **Step 1: Update the obsolete existing metadata test**

In `test/epub_engine/non_epub_metadata_test.dart`, update the file header comment to describe a first-page CBR cover rather than a deferred CBR cover. Rename and update `Rust CBR metadata defers the cover` to expect the first natural-sorted page:

```dart
test('Rust CBR metadata carries the first page as cover', () async {
  const path = _cbrFixture;
  final actual = await const RustEpubEngine().extractMetadata(path);

  expect(actual.title, 'mini');
  expect(actual.author, isEmpty);
  expect(actual.coverBytes, isNotNull);

  final raw = await rust.extractMetadataCbr(path: path);
  expect(raw.title, 'mini', reason: 'FFI title');
  expect(raw.author, isEmpty, reason: 'FFI author');
  expect(raw.coverBytes, isNotNull, reason: 'FFI cover present');

  final parsed = await rust.parseCbr(path: path);
  expect(
    raw.coverBytes,
    orderedEquals(parsed.pages.first.imageBytes),
    reason: 'FFI cover is the natural-first page',
  );
  final downscaled = prepareCover(raw.coverBytes);
  expect(
    actual.coverBytes,
    orderedEquals(downscaled!),
    reason: 'engine cover is the downscaled FFI cover',
  );
});
```

This is the only existing `test/` file authorized for update and commit by the owner's explicit narrow exception granted on 2026-12-30.

- [ ] **Step 2: Write the tracked Dart checks in `tool/cbr_scan_cover_checks.dart`**

Use a fake `PathProviderPlatform`, in-memory `AppDatabase.forTesting`, `SharedPreferences.setMockInitialValues({})`, and a `LibraryService` helper that subscribes to the next `MetadataStatusType.completed` before importing. Because `test/flutter_test_config.dart` does not apply to `tool/`, the checks file must initialize the environment itself:

```dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    blockLibraryForOnboardingTest = false;
    await RustLib.init();
  });

  // checks...
}
```

Add checks for:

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
expect(
  isRustCorruptCbrMetadataFailure('COMIC_ERROR: Cannot open CBR: Permission denied'),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure('LIMIT_STORAGE: reading page: disk full'),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'AnyhowException(INVALID_ARCHIVE: reading page page1.png: checksum mismatch)',
  ),
  isTrue,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'LIMIT_STORAGE: reading page INVALID_ARCHIVE.png: disk full',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'AnyhowException(LIMIT_STORAGE: reading page INVALID_ARCHIVE.png: disk full)',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'LIMIT_STORAGE: reading page Not a valid CBR.png: disk full',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'AnyhowException(COMIC_ERROR: reading page INVALID_ARCHIVE.png: permission denied)',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'AnyhowException(INVALID_ARCHIVE: reading page COMIC_ERROR.png: corrupt)',
  ),
  isTrue,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'Cannot open CBR: /books/Not a valid CBR.png: permission denied',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure(
    'AnyhowException(Cannot open CBR: /books/Not a valid CBR.png: permission denied)',
  ),
  isFalse,
);
expect(
  isRustCorruptCbrMetadataFailure('Not a valid CBR/RAR archive'),
  isTrue,
);
expect(
  isRustCorruptCbrMetadataFailure('prefix Not a valid CBR message'),
  isFalse,
);
```

3. Worker permanent-failure outcome: import the corrupted CBR, await the next metadata completed event, and assert `book.metadataComplete == true` and `book.coverPath == null`.

4. Worker retryable I/O outcome on Unix when permissions are enforced: copy `mini.cbr`, `chmod 000`, import, await completed, assert `book.metadataComplete == false` and `book.coverPath == null`. Restore `chmod 644`, call `service.resumeMetadataExtraction()`, await the next completed event, then assert `book.metadataComplete == true`, `book.coverPath != null`, and the cover file exists. Skip this check if opening the `000` file still succeeds, such as when running as root.

- [ ] **Step 3: Build the host Rust library and verify the classification checks fail**

Run: `cargo build --manifest-path rust/Cargo.toml --release`

Run: `flutter test tool/cbr_scan_cover_checks.dart`

Expected: The corrupt payload error is rethrown as a raw string instead of `FormatException`. If Task 1 is already applied, the permission retry check should pass. The existing metadata test may fail until the Dart production classifier and Rust changes are both applied.

- [ ] **Step 4: Implement the Dart metadata classifier in `lib/services/epub/rust_epub_engine.dart`**

Keep `isRustCorruptCbrFailure` exactly as it is. Add a private unwrapper and prefix-first classifier:

```dart
String _unwrapRustErrorMessage(Object error) {
  final raw = error.toString().trim();
  const wrapper = 'AnyhowException(';
  if (raw.startsWith(wrapper) && raw.endsWith(')')) {
    return raw.substring(wrapper.length, raw.length - 1).trim();
  }
  return raw;
}

bool isRustCorruptCbrMetadataFailure(Object error) {
  if (error is FormatException) return false;
  final message = _unwrapRustErrorMessage(error);
  const permanentPrefixes = [
    'INVALID_ARCHIVE:',
    'PASSWORD_REQUIRED:',
    'LIMIT_ARCHIVE:',
    'LIMIT_METADATA:',
    'LIMIT_PAGE:',
    'LIMIT_WORKSPACE:',
  ];
  for (final prefix in permanentPrefixes) {
    if (message.startsWith(prefix)) return true;
  }
  const transientPrefixes = [
    'COMIC_ERROR:',
    'LIMIT_STORAGE:',
    'NOT_FOUND:',
    'CANCELLED:',
    'Cannot open CBR:',
  ];
  for (final prefix in transientPrefixes) {
    if (message.startsWith(prefix)) return false;
  }
  // Only unprefixed legacy messages use phrase matching, and only at the start.
  const legacyPermanentPrefixes = [
    'CBR file too large',
    'Not a valid CBR',
    'Failed to extract CBR archive',
    'No images found in comic archive',
    'decompressed size exceeds',
  ];
  return legacyPermanentPrefixes.any(message.startsWith);
}
```

Make `_extractCbrMetadata` mirror `_extractCbzMetadata` but call `isRustCorruptCbrMetadataFailure(e)` in its catch block. Do not modify `_parseComic` or `isRustCorruptCbrFailure`.

Update Dart comments that still describe CBR covers as always deferred: CBR covers are extracted when page 0 is within the scan bound, and solid archives above the bound or scans whose cover read hits a scan-budget resource limit fall back to open-time backfill. Update the `LibraryService.setCoverIfMissing` comment to describe it as the fallback for missing covers, including deferred solid CBRs and older CBR imports.

- [ ] **Step 5: Rebuild, run the checks and obsolete test, and run analyzer**

Run: `cargo build --manifest-path rust/Cargo.toml --release`

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart tool/cbr_scan_cover_checks.dart`

Expected: PASS.

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart tool/cbr_scan_cover_checks.dart`

Expected: No issues.

- [ ] **Step 6: Commit Dart production, updated metadata test, and tracked checks**

```bash
git add lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart \
  test/epub_engine/non_epub_metadata_test.dart \
  tool/cbr_scan_cover_checks.dart
git diff --cached --name-status
# Expected exactly the four files above, including only the approved _test.dart file.
git commit -m "fix(metadata): classify CBR scan cover failures"
```

---

### Task 3: Verify over-bound solid CBR scan deferral and open-time fallback end to end, and wire automated checks

**Files:**
- Modify: `tool/cbr_scan_cover_checks.dart` (add the end-to-end fallback check)
- Add: `.github/workflows/cbr-checks.yml` (run the CBR metadata test and tracked checks on all PRs and pushes to `main`, with no path filters)
- Modify: `.github/workflows/release.yml` (build host Rust release library and run tracked Dart checks)
- Modify: `README.md` (document host build and tracked checks command)

**Interfaces:**
- Consumes: `LibraryService.importFileFast`, `MetadataStatusType.completed`, `ComicReaderController.loadComicPages`, `LibraryService.debugAttachDatabase`, `LibraryService.debugAddAll`, and `rust/tests/fixtures/cbr_over_bound_solid.cbr`.
- Produces: no production changes. The check proves that scan leaves the over-bound solid CBR coverless and that opening it through the controller backfills the cover. CI runs the check automatically after building the host release library.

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

The 30 second timeout allows solid extraction of the over-bound predecessor on slower hosts. This check covers the real over-bound solid scan deferral path and the controller's open-time backfill together.

- [ ] **Step 2: Wire the checks into GitHub Actions and README**

Create `.github/workflows/cbr-checks.yml` with `push` on `main` and `pull_request` triggers and no path filters, so changes to `EpubDtoMapper`, cover preparation, or any other dependency always run the checks. Use a single Ubuntu job that checks out the repo, sets up Flutter `3.47.7` with `subosito/flutter-action@v2` and stable Rust with `dtolnay/rust-toolchain@stable`, then runs:

```sh
flutter pub get
cargo build --manifest-path rust/Cargo.toml --release
flutter test test/epub_engine/non_epub_metadata_test.dart tool/cbr_scan_cover_checks.dart
```

Do not narrow this workflow with path filters. Keep `.github/workflows/rust.yml` unchanged unless a separate Rust-engine path update is needed.

In `.github/workflows/release.yml`'s `verify` job, build the host library before Dart tests:

```sh
cargo build --manifest-path rust/Cargo.toml --release
```

Update the Dart tests step to run all relevant checks explicitly:

```sh
flutter test test/tool
flutter test test/epub_engine/non_epub_metadata_test.dart
flutter test tool/cbr_scan_cover_checks.dart
```

In `README.md` under "Useful checks", add the host release build and tracked checks command so the documented local entry point builds a fresh native library:

```sh
cargo build --manifest-path rust/Cargo.toml --release
flutter test tool/cbr_scan_cover_checks.dart
```

Keep the existing `flutter analyze`, `flutter test`, and `cargo test` lines.

- [ ] **Step 3: Rebuild, run the updated tracked checks, and validate CI config**

Run: `cargo build --manifest-path rust/Cargo.toml --release`

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart tool/cbr_scan_cover_checks.dart`

Expected: PASS.

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart tool/cbr_scan_cover_checks.dart`

Expected: No issues.

Check the workflow YAML syntax with the repository's available YAML parser or by inspecting the diff for correct indentation and quoting.

- [ ] **Step 4: Commit the end-to-end check and automated CI wiring**

```bash
git add tool/cbr_scan_cover_checks.dart .github/workflows/cbr-checks.yml \
  .github/workflows/release.yml README.md
git diff --cached --name-status
# Expected exactly the four files above.
git commit -m "test(comic): backfill deferred solid CBR covers on open"
```

---

## Final Verification

- [ ] Verify the new fixture generator is independent and deterministic:

Run: `cargo run --manifest-path rust/Cargo.toml --example build_cbr_over_bound_fixture`

Run: `git diff --exit-code test/fixtures/epub/mini.cbr rust/tests/fixtures/cbr_over_bound_solid.cbr`

Expected: no diff after regenerating the new fixture; `mini.cbr` is unchanged.

- [ ] Run Rust tests:

Run: `cargo test --manifest-path rust/Cargo.toml --test comic_fixtures`

Expected: PASS.

Run: `cargo test --manifest-path rust/Cargo.toml --lib epub::comic::tests`

Expected: PASS.

- [ ] Build the fresh host Rust library before any Dart verification:

Run: `cargo build --manifest-path rust/Cargo.toml --release`

Expected: PASS.

- [ ] Run Dart checks and related tests including the updated existing metadata test:

Run: `flutter test test/epub_engine/non_epub_metadata_test.dart tool/cbr_scan_cover_checks.dart test/comic_controller_test.dart test/library_service_test.dart test/epub_engine/cbr_rust_test.dart`

Expected: PASS.

- [ ] Run analyzer on touched Dart files and tracked checks:

Run: `flutter analyze lib/services/epub/rust_epub_engine.dart lib/services/library_service.dart tool/cbr_scan_cover_checks.dart`

Expected: No issues.

- [ ] Confirm workflow wiring, committed files, and staging policy:

Run: `git status --short`

Expected: no task files remain modified or untracked; only the pre-existing untracked `.freebuff/` may remain.

Run: `git log --oneline "$BASE"..HEAD`

Expected: exactly the three implementation commits from Tasks 1, 2, and 3.

Run: `git diff --name-status "$BASE"..HEAD`

Expected exactly these paths:

```text
M  README.md
A  .github/workflows/cbr-checks.yml
M  .github/workflows/release.yml
M  lib/services/epub/rust_epub_engine.dart
M  lib/services/library_service.dart
M  rust/src/api/epub.rs
M  rust/src/epub/comic.rs
A  rust/examples/build_cbr_over_bound_fixture.rs
A  rust/tests/fixtures/cbr_over_bound_solid.cbr
M  rust/tests/comic_fixtures.rs
M  test/epub_engine/non_epub_metadata_test.dart
A  tool/cbr_scan_cover_checks.dart
```

Expected: the diff contains no `frb_generated` files, no `test/` file other than the explicitly approved `test/epub_engine/non_epub_metadata_test.dart`, and no other `_test.dart` files. If any extra path appears, stop and correct the commit history before finishing.
