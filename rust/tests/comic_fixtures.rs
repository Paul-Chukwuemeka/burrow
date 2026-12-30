//! Integration tests for the CBZ comic parser (`rust/src/epub/comic.rs`),
//! driven by the committed synthetic fixture `test/fixtures/epub/mini.cbz`.
//!
//! These pin the Dart-engine port contract (`DocumentParser._parseComicBook`,
//! CBZ branch):
//! - only image entries become pages (`.txt` is filtered out);
//! - pages are natural-sorted (`page1, page2, page10`, not archive order);
//! - per-page intrinsic dimensions come from the image headers;
//! - the cover is the first page's bytes;
//! - corrupt/empty archives fail with the Dart engine's messages verbatim.
//!
//! `cargo test` runs with `rust/` as the working directory, so fixtures are
//! resolved via `CARGO_MANIFEST_DIR`.

use rust_lib_burrow::epub::comic::{
    decode_image_dimensions, extract_metadata_cbr, is_image_entry, parse_cbz, CbrPageSource,
    MAX_SOLID_COVER_PREDECESSOR_BYTES,
};
use std::io::Write;
use std::sync::atomic::{AtomicU64, Ordering};

fn fixture(name: &str) -> String {
    format!(
        "{}/../test/fixtures/epub/{name}",
        env!("CARGO_MANIFEST_DIR")
    )
}

static COUNTER: AtomicU64 = AtomicU64::new(0);

/// A temp file deleted on drop, for the error tests.
struct TempFile(std::path::PathBuf);

impl TempFile {
    fn new(suffix: &str) -> Self {
        let id = COUNTER.fetch_add(1, Ordering::SeqCst);
        Self(std::env::temp_dir().join(format!(
            "burrow-comic-test-{}-{}{suffix}",
            std::process::id(),
            id
        )))
    }

    fn path_str(&self) -> &str {
        self.0.to_str().unwrap()
    }
}

impl Drop for TempFile {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

/// Writes a stored (uncompressed) ZIP to a temp path for the error tests.
fn write_zip(entries: &[(&str, &[u8])]) -> TempFile {
    let tmp = TempFile::new(".zip");
    let file = std::fs::File::create(&tmp.0).unwrap();
    let mut writer = zip::ZipWriter::new(file);
    for (name, data) in entries {
        writer
            .start_file(
                *name,
                zip::write::SimpleFileOptions::default()
                    .compression_method(zip::CompressionMethod::Stored),
            )
            .unwrap();
        writer.write_all(data).unwrap();
    }
    writer.finish().unwrap();
    tmp
}

#[test]
fn mini_cbz_pages_are_natural_sorted_with_dimensions() {
    let parsed = parse_cbz(&fixture("mini.cbz")).unwrap();
    let names: Vec<&str> = parsed.pages.iter().map(|p| p.entry_name.as_str()).collect();
    // Archive order is page10, notes.txt, page2, page1: only a natural sort
    // yields page1 < page2 < page10 (Review Focus #3).
    assert_eq!(names, vec!["page1.png", "page2.png", "page10.png"]);
    assert_eq!(
        parsed
            .pages
            .iter()
            .map(|p| p.title.as_str())
            .collect::<Vec<_>>(),
        vec!["page1", "page2", "page10"]
    );
    assert_eq!(
        parsed
            .pages
            .iter()
            .map(|p| (p.width, p.height))
            .collect::<Vec<_>>(),
        vec![(4, 4), (8, 6), (6, 8)]
    );
    for page in &parsed.pages {
        assert!(!page.image_bytes.is_empty());
    }
}

#[test]
fn mini_cbz_cover_is_the_first_page() {
    let parsed = parse_cbz(&fixture("mini.cbz")).unwrap();
    assert_eq!(parsed.cover_bytes, parsed.pages[0].image_bytes);
}

#[test]
fn image_entry_filter_matches_dart_extensions() {
    for ext in ["jpg", "jpeg", "png", "gif", "webp", "bmp"] {
        assert!(is_image_entry(&format!("page.{ext}")), ".{ext}");
        assert!(
            is_image_entry(&format!("page.{ext}", ext = ext.to_uppercase())),
            "upper .{ext}"
        );
    }
    for name in ["notes.txt", "pic.svg", "pic.tiff", "noext", "jpg"] {
        assert!(!is_image_entry(name), "{name}");
    }
}

#[test]
fn image_dimensions_from_headers() {
    // PNG: width at 16, height at 20 (big-endian).
    let mut png = vec![0u8; 24];
    png[0..4].copy_from_slice(&[0x89, 0x50, 0x4E, 0x47]);
    png[16..20].copy_from_slice(&[0, 0, 0, 8]);
    png[20..24].copy_from_slice(&[0, 0, 0, 6]);
    assert_eq!(decode_image_dimensions(&png), (8, 6));
    // GIF: little-endian uint16 at 6/8.
    let gif = [0x47, 0x49, 0x46, 0, 0, 0, 8, 0, 6, 0];
    assert_eq!(decode_image_dimensions(&gif), (8, 6));
    // Garbage is unknown, never an error.
    assert_eq!(decode_image_dimensions(b"not an image"), (0, 0));
    assert_eq!(decode_image_dimensions(&[]), (0, 0));
}

#[test]
fn missing_file_is_not_a_valid_cbz() {
    let err = parse_cbz("/nonexistent-burrow-dir/missing.cbz").unwrap_err();
    assert_eq!(err, "Not a valid CBZ file");
}

#[test]
fn garbage_bytes_are_not_a_valid_cbz_archive() {
    let tmp = TempFile::new(".cbz");
    std::fs::write(&tmp.0, b"this is not a zip").unwrap();
    let err = parse_cbz(tmp.path_str()).unwrap_err();
    assert_eq!(err, "Not a valid CBZ/ZIP archive");
}

#[test]
fn archive_without_images_is_rejected_like_dart() {
    let tmp = write_zip(&[("notes.txt", b"no pages here")]);
    let err = parse_cbz(tmp.path_str()).unwrap_err();
    assert_eq!(err, "No images found in comic archive");
}

fn png_bytes(width: u32, height: u32) -> Vec<u8> {
    let mut out = vec![
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44,
        0x52,
    ];
    out.extend_from_slice(&width.to_be_bytes());
    out.extend_from_slice(&height.to_be_bytes());
    out
}

fn write_test_cbr(entries: &[(&str, &[u8])], solid: bool) -> TempFile {
    let mut builder = rars::Builder::new(rars::ArchiveVersion::Rar50).solid(solid);
    for (name, data) in entries {
        builder
            .add_bytes(name.as_bytes().to_vec(), data.to_vec(), None, None)
            .expect("queue member");
    }
    let bytes = builder.to_bytes().expect("encode RAR");
    let tmp = TempFile::new(".cbr");
    std::fs::write(&tmp.0, bytes).unwrap();
    tmp
}

#[test]
fn cbr_metadata_uses_natural_first_page_and_skips_cheap_solid_predecessor() {
    let page10 = png_bytes(6, 8);
    let page1 = png_bytes(4, 4);
    let normal = write_test_cbr(&[("page10.png", &page10), ("page1.png", &page1)], false);
    assert_eq!(
        extract_metadata_cbr(normal.path_str())
            .unwrap()
            .cover_bytes
            .as_deref(),
        Some(page1.as_slice())
    );

    let solid = write_test_cbr(&[("page10.png", &page10), ("page1.png", &page1)], true);
    assert_eq!(
        extract_metadata_cbr(solid.path_str())
            .unwrap()
            .cover_bytes
            .as_deref(),
        Some(page1.as_slice())
    );
}

#[test]
fn cbr_metadata_reads_cover_through_allowed_substantial_predecessor() {
    let predecessor = vec![0u8; 2 * 1024 * 1024];
    assert!(predecessor.len() as u64 <= MAX_SOLID_COVER_PREDECESSOR_BYTES);
    let page1 = png_bytes(4, 4);
    let path = write_test_cbr(&[("page10.png", &predecessor), ("page1.png", &page1)], true);
    let metadata = extract_metadata_cbr(path.path_str()).unwrap();
    assert_eq!(metadata.cover_bytes.as_deref(), Some(page1.as_slice()));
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
    let tmp = TempFile::new(".cbr");
    std::fs::write(&tmp.0, &bytes).unwrap();
    let err = extract_metadata_cbr(tmp.path_str()).unwrap_err();
    assert!(
        err.starts_with("INVALID_ARCHIVE: reading page page1.png"),
        "{err}"
    );
    assert!(!err.contains("Not a valid CBR"));
}

#[cfg(unix)]
#[test]
fn cbr_metadata_open_permission_error_stays_transient_and_reader_mapping_is_unchanged() {
    use std::os::unix::fs::PermissionsExt;
    let tmp = TempFile::new(".cbr");
    std::fs::write(&tmp.0, std::fs::read(fixture("mini.cbr")).unwrap()).unwrap();
    std::fs::set_permissions(&tmp.0, std::fs::Permissions::from_mode(0o000)).unwrap();
    if std::fs::File::open(&tmp.0).is_ok() {
        std::fs::set_permissions(&tmp.0, std::fs::Permissions::from_mode(0o644)).unwrap();
        return;
    }

    let metadata_err = CbrPageSource::open_for_metadata(tmp.path_str())
        .err()
        .expect("metadata open fails");
    assert!(
        metadata_err.starts_with("COMIC_ERROR: Cannot open CBR:"),
        "{metadata_err}"
    );
    assert!(!metadata_err.contains("INVALID_ARCHIVE"));

    let reader_err = CbrPageSource::open(tmp.path_str(), None)
        .err()
        .expect("reader open fails");
    assert!(
        reader_err.starts_with("INVALID_ARCHIVE: Not a valid CBR/RAR archive"),
        "{reader_err}"
    );
    assert!(!reader_err.starts_with("COMIC_ERROR:"));

    std::fs::set_permissions(&tmp.0, std::fs::Permissions::from_mode(0o644)).unwrap();
}
