//! CBZ/CBR comic parsing: image entries as full-page chapters.
//!
//! A direct port of the CBZ/CBR branches of Dart's
//! `DocumentParser._parseComicBook` (`lib/services/document_parser.dart`):
//! image entries (and only image entries) are natural-sorted, each becomes a
//! chapter holding a single full-width
//! [`ImageRun`](crate::epub::project::ImageRunDto)-shaped page, and the first
//! page doubles as the cover. Unlike the EPUB path, page bytes cross the FFI
//! by value: comics have no OPF handle for on-demand hydration, so the DTO
//! carries them.
//!
//! Two Dart helpers are ported verbatim because `comic_page_provider.dart`
//! shares them: [`is_image_entry`] (`_isImage`) and
//! [`decode_image_dimensions`] (`_decodeImageDimensions`, PNG/JPEG/GIF/
//! BMP/WebP/SVG header sniffing with a `(0, 0)` unknown fallback).
//!
//! CBZ entries come from the ZIP reader ([`EpubArchive::open_comic`]); CBR
//! entries come from the pure-Rust [`rars`] crate (Apache-2.0, no UnRAR
//! licence involved). Both funnels share [`assemble_comic_pages`], so page
//! order, titles and cover selection cannot diverge by format.

use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::thread::JoinHandle;

use regex::Regex;

use super::container::{EpubArchive, MAX_COMIC_COMPRESSED_BYTES, MAX_DECOMPRESSED_BYTES};
use super::filename;
use super::model::MetadataDto;
use super::opf::natural_compare;

/// Image extensions the Dart parser recognises (lowercased, with the dot).
const IMAGE_EXTS: [&str; 6] = [".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp"];

/// One comic page: the equivalent of a Dart `Chapter`'s single
/// full-page `ImageRun` (title, raw entry name, bytes, intrinsic size).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ComicPageDto {
    pub title: String,
    pub entry_name: String,
    pub image_bytes: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// A parsed CBZ: natural-sorted pages plus the cover (the first page's bytes,
/// matching Dart's `_parseComicBook`, which returns the cover un-downscaled
/// on the parse path).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ParsedComicDto {
    pub pages: Vec<ComicPageDto>,
    pub cover_bytes: Vec<u8>,
}

/// Per-page / per-member output ceiling for lazy comic reads.
pub const MAX_LAZY_PAGE_BYTES: u64 = 512 * 1024 * 1024;
/// Maximum number of archive entries inspected while indexing a lazy comic.
pub const MAX_ARCHIVE_ENTRIES: usize = 100_000;
/// Maximum combined archive entry-name metadata kept while indexing.
pub const MAX_ARCHIVE_METADATA_BYTES: usize = 32 * 1024 * 1024;
/// Maximum number of image pages in a lazy comic.
pub const MAX_COMIC_PAGES: usize = 20_000;
/// Maximum declared decoded predecessor bytes for reading a solid CBR cover
/// during scan. Larger solid archives defer the cover to open-time backfill.
pub const MAX_SOLID_COVER_PREDECESSOR_BYTES: u64 = 4 * 1024 * 1024;

const MAX_RAR_HEADER_COUNT: u64 = 100_000;
const MAX_RAR_HEADER_BYTES: u64 = 64 * 1024 * 1024;
const MAX_RAR_WORKSPACE_BYTES: u64 = 64 * 1024 * 1024;
const MAX_RAR_DICTIONARY_BYTES: u64 = 64 * 1024 * 1024;
const MAX_RAR5_BUFFERED_DECODE_BYTES: u64 = 8 * 1024 * 1024;
const MAX_RAR_SCRATCH_BYTES: u64 = 512 * 1024 * 1024;
const MAX_RAR_FILTER_MEMORY_BYTES: u64 = 8 * 1024 * 1024;
const MAX_SOLID_DECLARED_BYTES: u64 = 16 * 1024 * 1024 * 1024;

/// File-backed CBZ index. Opening reads directory metadata, not page payloads.
pub struct CbzPageSource {
    archive: Mutex<zip::ZipArchive<File>>,
    pages: Vec<(usize, String)>,
}

impl CbzPageSource {
    pub fn open(path: &str) -> Result<Self, String> {
        let file = File::open(path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                "NOT_FOUND: file not found".to_string()
            } else {
                format!("Not a valid CBZ file: {e}")
            }
        })?;
        let archive =
            zip::ZipArchive::new(file).map_err(|_| "Not a valid CBZ/ZIP archive".to_string())?;
        if archive.len() > MAX_ARCHIVE_ENTRIES {
            return Err(format!(
                "LIMIT_ARCHIVE: archive has {} entries (limit {MAX_ARCHIVE_ENTRIES})",
                archive.len()
            ));
        }
        let mut pages = Vec::new();
        let mut metadata_bytes = 0usize;
        for index in 0..archive.len() {
            let entry = archive
                .by_index_data(index)
                .map_err(|e| format!("INVALID_ARCHIVE: cannot read comic entry {index}: {e}"))?;
            let name = entry.name().map_err(|e| {
                format!("INVALID_ARCHIVE: comic entry {index} has an invalid name: {e}")
            })?;
            metadata_bytes = metadata_bytes.saturating_add(name.len());
            if metadata_bytes > MAX_ARCHIVE_METADATA_BYTES {
                return Err(format!(
                    "LIMIT_METADATA: archive entry names exceed {} MB",
                    MAX_ARCHIVE_METADATA_BYTES / (1024 * 1024)
                ));
            }
            if entry.is_dir() || !is_image_entry(&name) {
                continue;
            }
            if entry.encrypted() {
                return Err(format!("PASSWORD_REQUIRED: page {name} is encrypted"));
            }
            if pages.len() >= MAX_COMIC_PAGES {
                return Err(format!(
                    "LIMIT_METADATA: comic has more than {MAX_COMIC_PAGES} pages"
                ));
            }
            pages.push((index, name.to_string()));
        }
        pages.sort_by(|a, b| natural_compare(&a.1, &b.1).then(a.0.cmp(&b.0)));
        if pages.is_empty() {
            return Err("No images found in comic archive".to_string());
        }
        Ok(Self {
            archive: Mutex::new(archive),
            pages,
        })
    }

    pub fn page_names(&self) -> Vec<String> {
        self.pages.iter().map(|(_, name)| name.clone()).collect()
    }

    pub fn page_count(&self) -> usize {
        self.pages.len()
    }

    pub fn read_page(&self, index: usize) -> Result<Vec<u8>, String> {
        let (archive_index, name) = self
            .pages
            .get(index)
            .ok_or_else(|| format!("Page index out of range: {index}"))?;
        let mut archive = self.archive.lock().map_err(|e| e.to_string())?;
        let mut entry = archive.by_index(*archive_index).map_err(|e| {
            let text = e.to_string();
            let lower = text.to_lowercase();
            if lower.contains("password") || lower.contains("encrypted") {
                format!("PASSWORD_REQUIRED: page {name}: {e}")
            } else {
                format!("INVALID_ARCHIVE: cannot open comic page {name}: {e}")
            }
        })?;
        if entry.size() > MAX_LAZY_PAGE_BYTES {
            return Err(format!(
                "LIMIT_PAGE: page {name} is {} MB (limit {} MB)",
                entry.size() / (1024 * 1024),
                MAX_LAZY_PAGE_BYTES / (1024 * 1024)
            ));
        }
        let initial = entry.size().min(16 * 1024 * 1024) as usize;
        let mut bytes = Vec::with_capacity(initial);
        entry
            .by_ref()
            .take(MAX_LAZY_PAGE_BYTES + 1)
            .read_to_end(&mut bytes)
            .map_err(|e| {
                let text = e.to_string();
                let lower = text.to_lowercase();
                if lower.contains("password") || lower.contains("encrypted") {
                    format!("PASSWORD_REQUIRED: page {name}: {e}")
                } else {
                    format!("INVALID_ARCHIVE: cannot read comic page {name}: {e}")
                }
            })?;
        if bytes.len() as u64 > MAX_LAZY_PAGE_BYTES {
            return Err(format!(
                "LIMIT_PAGE: page {name} exceeds {} MB",
                MAX_LAZY_PAGE_BYTES / (1024 * 1024)
            ));
        }
        Ok(bytes)
    }
}

#[derive(Debug, Clone)]
struct CbrPageEntry {
    member_index: usize,
    name: String,
    unpacked_size: u64,
}

/// File-backed CBR index with bounded per-page reads and a solid extraction job.
pub struct CbrPageSource {
    archive: Arc<rars::Archive>,
    pages: Vec<CbrPageEntry>,
    solid: bool,
    scratch: Option<rars::Rar50Scratch>,
    read_lock: Mutex<()>,
    job: Mutex<Option<SolidJob>>,
}

struct SolidJob {
    cancel: rars::ReadCancellation,
    state: Arc<SolidState>,
    cache_dir: PathBuf,
    join: Option<JoinHandle<()>>,
}

struct SolidState {
    inner: Mutex<SolidInner>,
    cv: Condvar,
}

struct SolidInner {
    running: bool,
    completed: u32,
    total: u32,
    ready: Vec<bool>,
    error: Option<String>,
}

/// Progress/status snapshot for a solid extraction job.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SolidProgress {
    pub running: bool,
    pub completed: u32,
    pub total: u32,
    pub ready: Vec<bool>,
    pub error: Option<String>,
    pub cancelled: bool,
}

impl CbrPageSource {
    pub fn open(path: &str, scratch_dir: Option<&str>) -> Result<Self, String> {
        Self::open_with_transient_mapping(path, scratch_dir, false)
    }

    pub fn open_for_metadata(path: &str) -> Result<Self, String> {
        Self::open_with_transient_mapping(path, None, true)
    }

    fn open_with_transient_mapping(
        path: &str,
        scratch_dir: Option<&str>,
        metadata_transient_io: bool,
    ) -> Result<Self, String> {
        let metadata = std::fs::metadata(path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                "NOT_FOUND: file not found".to_string()
            } else {
                format!("Cannot open CBR: {e}")
            }
        })?;
        if metadata.is_dir() {
            return Err("INVALID_ARCHIVE: Not a valid CBR/RAR archive".to_string());
        }
        let parse_options = rars::ArchiveReadOptions::new()
            .with_max_header_count(MAX_RAR_HEADER_COUNT)
            .with_max_header_bytes(MAX_RAR_HEADER_BYTES);
        let archive = rars::ArchiveReader::read_path_with_options(path, parse_options).map_err(
            |e| match e.kind() {
                rars::ErrorKind::PasswordRequired | rars::ErrorKind::BadPassword => {
                    format!("PASSWORD_REQUIRED: archive headers are encrypted: {e}")
                }
                rars::ErrorKind::UnsupportedFormat | rars::ErrorKind::InvalidArchive => {
                    "INVALID_ARCHIVE: Not a valid CBR/RAR archive".to_string()
                }
                rars::ErrorKind::ResourceLimit => {
                    format!("LIMIT_ARCHIVE: archive headers exceed limits: {e}")
                }
                rars::ErrorKind::Io | rars::ErrorKind::SourceChanged if metadata_transient_io => {
                    format!("COMIC_ERROR: Cannot open CBR: {e}")
                }
                _ => format!("INVALID_ARCHIVE: Not a valid CBR/RAR archive: {e}"),
            },
        )?;

        let solid = archive_is_solid(&archive);
        let mut pages: Vec<CbrPageEntry> = Vec::new();
        let mut metadata_bytes = 0usize;
        let mut encrypted_payload = false;
        for (member_index, member) in archive.member_refs().enumerate() {
            if member_index >= MAX_ARCHIVE_ENTRIES {
                return Err(format!(
                    "LIMIT_METADATA: archive has more than {MAX_ARCHIVE_ENTRIES} entries"
                ));
            }
            metadata_bytes = metadata_bytes.saturating_add(member.name_bytes().len());
            if metadata_bytes > MAX_ARCHIVE_METADATA_BYTES {
                return Err(format!(
                    "LIMIT_METADATA: archive entry names exceed {} MB",
                    MAX_ARCHIVE_METADATA_BYTES / (1024 * 1024)
                ));
            }
            if member.is_directory() || member.is_redirection() {
                continue;
            }
            let owned = member.to_owned();
            if owned.meta.is_encrypted {
                encrypted_payload = true;
            }
            let name = owned.meta.name_lossy();
            if !is_image_entry(&name) {
                continue;
            }
            if pages.len() >= MAX_COMIC_PAGES {
                return Err(format!(
                    "LIMIT_METADATA: comic has more than {MAX_COMIC_PAGES} pages"
                ));
            }
            if owned.meta.unpacked_size > MAX_LAZY_PAGE_BYTES {
                return Err(format!(
                    "LIMIT_PAGE: page {name} is {} MB (limit {} MB)",
                    owned.meta.unpacked_size / (1024 * 1024),
                    MAX_LAZY_PAGE_BYTES / (1024 * 1024)
                ));
            }
            if owned.meta.is_encrypted {
                return Err(format!("PASSWORD_REQUIRED: page {name} is encrypted"));
            }
            pages.push(CbrPageEntry {
                member_index,
                name,
                unpacked_size: owned.meta.unpacked_size,
            });
        }
        if pages.is_empty() {
            return Err("No images found in comic archive".to_string());
        }
        if solid && encrypted_payload {
            return Err("PASSWORD_REQUIRED: solid archive members are encrypted".to_string());
        }
        pages.sort_by(|a, b| {
            natural_compare(&a.name, &b.name).then(a.member_index.cmp(&b.member_index))
        });

        let scratch = match scratch_dir.filter(|d| !d.is_empty()) {
            Some(dir) => {
                std::fs::create_dir_all(dir)
                    .map_err(|e| format!("LIMIT_STORAGE: cannot create scratch directory: {e}"))?;
                Some(
                    rars::Rar50Scratch::new(dir, MAX_RAR_SCRATCH_BYTES)
                        .with_filter_memory_limit(MAX_RAR_FILTER_MEMORY_BYTES),
                )
            }
            None => None,
        };

        Ok(Self {
            archive: Arc::new(archive),
            pages,
            solid,
            scratch,
            read_lock: Mutex::new(()),
            job: Mutex::new(None),
        })
    }

    pub fn page_names(&self) -> Vec<String> {
        self.pages.iter().map(|p| p.name.clone()).collect()
    }

    pub fn page_count(&self) -> usize {
        self.pages.len()
    }

    pub fn is_solid(&self) -> bool {
        self.solid
    }

    pub fn has_solid_job(&self) -> bool {
        self.job.lock().map(|slot| slot.is_some()).unwrap_or(false)
    }

    pub fn declared_page_bytes(&self) -> u64 {
        self.pages
            .iter()
            .fold(0u64, |acc, p| acc.saturating_add(p.unpacked_size))
    }

    fn read_options<'a>(&'a self, total: Option<u64>) -> rars::ArchiveReadOptions<'a> {
        let mut opts = rars::ArchiveReadOptions::new()
            .with_max_reader_workspace_bytes(MAX_RAR_WORKSPACE_BYTES)
            .with_max_member_output_bytes(MAX_LAZY_PAGE_BYTES)
            .with_rar50_dictionary_size_limit(MAX_RAR_DICTIONARY_BYTES)
            .with_rar50_buffered_decode_limit(MAX_RAR5_BUFFERED_DECODE_BYTES);
        if let Some(total) = total {
            opts = opts.with_max_total_output_bytes(total);
        }
        if let Some(scratch) = &self.scratch {
            opts = opts.with_rar50_scratch(scratch);
        }
        opts
    }

    pub fn read_page(&self, index: usize) -> Result<Vec<u8>, String> {
        let page = self
            .pages
            .get(index)
            .ok_or_else(|| format!("Page index out of range: {index}"))?;
        let _guard = self.read_lock.lock().map_err(|e| e.to_string())?;
        // Solid archives need their predecessors decoded to reach a page. The
        // background cache pass is the normal reading path, but a direct read
        // still works: predecessors spill to a sink and must not consume the
        // page-readable total-output budget. Each member (including discarded
        // predecessors) remains bounded by the per-member output limit.
        let total = if self.solid {
            None
        } else {
            Some(MAX_LAZY_PAGE_BYTES)
        };
        let options = self.read_options(total);
        let bytes = self
            .archive
            .read_member_at_with_options(page.member_index, options)
            .map_err(|e| map_rars_error(&e, &format!("reading page {}", page.name)))?
            .ok_or_else(|| format!("Entry not found: {}", page.name))?;
        Ok(bytes)
    }

    /// Reads page 0 for scan metadata when that read is cheap and bounded.
    ///
    /// Non-solid archives read only page 0. Solid archives read page 0 only
    /// when the declared decoded bytes of all preceding file-like members fit
    /// within `max_solid_predecessor_bytes`; larger solid archives defer the
    /// cover to open-time backfill. A scan-budget `ResourceLimit` also defers.
    pub fn read_cover_for_scan(
        &self,
        max_solid_predecessor_bytes: u64,
    ) -> Result<Option<Vec<u8>>, String> {
        let page = self
            .pages
            .first()
            .ok_or_else(|| "No images found in comic archive".to_string())?;
        if !self.solid {
            return self.read_page(0).map(Some);
        }
        let predecessor_bytes = self
            .archive
            .member_refs()
            .take(page.member_index)
            .filter(|member| !member.is_directory() && !member.is_redirection())
            .fold(0u64, |total, member| {
                total.saturating_add(member.to_owned().meta.unpacked_size)
            });
        if predecessor_bytes > max_solid_predecessor_bytes {
            return Ok(None);
        }
        let total_output_limit = predecessor_bytes.saturating_add(page.unpacked_size);
        self.read_solid_cover_with_total_limit(page, total_output_limit)
    }

    fn read_solid_cover_with_total_limit(
        &self,
        page: &CbrPageEntry,
        total_output_limit: u64,
    ) -> Result<Option<Vec<u8>>, String> {
        let _guard = self.read_lock.lock().map_err(|e| e.to_string())?;
        let options = self.read_options(Some(total_output_limit));
        let result = self
            .archive
            .read_member_at_with_options(page.member_index, options);
        scan_cover_read_outcome(result, &format!("reading page {}", page.name))
    }

    /// Starts the background sequential extraction pass used for solid CBRs.
    pub fn start_solid_extraction(
        &self,
        cache_dir: &str,
        cache_quota_bytes: u64,
    ) -> Result<(), String> {
        if !self.solid {
            return Err("INVALID_OPTION: archive is not solid".to_string());
        }
        if cache_quota_bytes == 0 {
            return Err("LIMIT_STORAGE: cache quota is zero".to_string());
        }
        let declared = self.declared_page_bytes();
        if declared > cache_quota_bytes {
            return Err(format!(
                "LIMIT_STORAGE: solid comic pages declare {} MB, exceeding the {} MB cache quota; convert the archive to CBZ or free space",
                declared / (1024 * 1024),
                cache_quota_bytes / (1024 * 1024)
            ));
        }
        let dir = PathBuf::from(cache_dir);
        std::fs::create_dir_all(&dir)
            .map_err(|e| format!("LIMIT_STORAGE: cannot create cache directory: {e}"))?;
        if let Some(free) = available_bytes(&dir) {
            // Leave a small margin for filesystem metadata.
            let needed = declared.saturating_add(1024 * 1024);
            if free < needed {
                return Err(format!(
                    "LIMIT_STORAGE: solid comic needs {} MB but only {} MB is available; convert the archive to CBZ or free space",
                    needed / (1024 * 1024),
                    free / (1024 * 1024)
                ));
            }
        }
        // Total output includes discarded solid predecessors (non-image files)
        // and is checked against the archive's declared sizes.
        let mut declared_total: u64 = 0;
        for member in self.archive.members() {
            if member.meta.is_directory || member.meta.is_redirection {
                continue;
            }
            declared_total = declared_total.saturating_add(member.meta.unpacked_size);
        }
        if declared_total > MAX_SOLID_DECLARED_BYTES {
            return Err(format!(
                "LIMIT_ARCHIVE: solid archive declares {} GB of decoded data (limit {} GB)",
                declared_total / (1024 * 1024 * 1024),
                MAX_SOLID_DECLARED_BYTES / (1024 * 1024 * 1024)
            ));
        }

        let mut job_slot = self.job.lock().map_err(|e| e.to_string())?;
        if let Some(existing) = job_slot.as_ref() {
            if existing
                .state
                .inner
                .lock()
                .map(|g| g.running)
                .unwrap_or(false)
            {
                return Err("Solid extraction is already running".to_string());
            }
        }
        let total = self.pages.len() as u32;
        let state = Arc::new(SolidState {
            inner: Mutex::new(SolidInner {
                running: true,
                completed: 0,
                total,
                ready: vec![false; self.pages.len()],
                error: None,
            }),
            cv: Condvar::new(),
        });
        let cancel = rars::ReadCancellation::new();
        let archive = Arc::clone(&self.archive);
        let scratch = self.scratch.clone();
        let pages = self.pages.clone();
        let dir_for_thread = dir.clone();
        let state_for_thread = Arc::clone(&state);
        let cancel_for_thread = cancel.clone();
        let join = std::thread::Builder::new()
            .name("burrow-cbr-solid".to_string())
            .spawn(move || {
                run_solid_extraction(
                    archive,
                    scratch,
                    pages,
                    dir_for_thread,
                    cache_quota_bytes,
                    declared_total,
                    cancel_for_thread,
                    state_for_thread,
                );
            })
            .map_err(|e| format!("Could not start solid extraction: {e}"))?;
        *job_slot = Some(SolidJob {
            cancel,
            state,
            cache_dir: dir,
            join: Some(join),
        });
        Ok(())
    }

    pub fn solid_progress(&self) -> SolidProgress {
        let Ok(job_slot) = self.job.lock() else {
            return SolidProgress::default();
        };
        let Some(job) = job_slot.as_ref() else {
            return SolidProgress {
                total: self.pages.len() as u32,
                ..Default::default()
            };
        };
        let progress = match job.state.inner.lock() {
            Ok(inner) => SolidProgress {
                running: inner.running,
                completed: inner.completed,
                total: inner.total,
                ready: inner.ready.clone(),
                error: inner.error.clone(),
                cancelled: job.cancel.is_cancelled(),
            },
            Err(_) => SolidProgress {
                total: self.pages.len() as u32,
                error: Some("Solid extraction state is unavailable".to_string()),
                ..Default::default()
            },
        };
        progress
    }

    /// Waits for page [index] from the solid cache, blocking until the
    /// background pass reaches it (or fails/cancels).
    pub fn read_solid_page(&self, index: usize) -> Result<Vec<u8>, String> {
        if index >= self.pages.len() {
            return Err(format!("Page index out of range: {index}"));
        }
        let (state, cache_dir, cancel) = {
            let Ok(job_slot) = self.job.lock() else {
                return Err("Solid extraction is unavailable".to_string());
            };
            let Some(job) = job_slot.as_ref() else {
                return Err("Solid extraction has not been started".to_string());
            };
            (
                Arc::clone(&job.state),
                job.cache_dir.clone(),
                job.cancel.clone(),
            )
        };
        let mut inner = state.inner.lock().map_err(|e| e.to_string())?;
        loop {
            if let Some(error) = inner.error.clone() {
                return Err(error);
            }
            if inner.ready[index] {
                drop(inner);
                let path = cache_dir.join(page_file_name(index));
                return match std::fs::read(&path) {
                    Ok(bytes) => Ok(bytes),
                    Err(read_error) => {
                        // An extraction error cleans up the cache after
                        // publishing the failure; report that root cause rather
                        // than a cleanup-induced read failure.
                        if let Ok(inner) = state.inner.lock() {
                            if let Some(error) = inner.error.clone() {
                                return Err(error);
                            }
                        }
                        Err(format!(
                            "LIMIT_STORAGE: cannot read cached page {index}: {read_error}"
                        ))
                    }
                };
            }
            if !inner.running {
                return if cancel.is_cancelled() {
                    Err("CANCELLED: solid extraction was cancelled".to_string())
                } else {
                    Err(format!("Page {index} was not extracted"))
                };
            }
            let (guard, timeout) = state
                .cv
                .wait_timeout(inner, std::time::Duration::from_millis(250))
                .map_err(|e| e.to_string())?;
            inner = guard;
            if timeout.timed_out() && cancel.is_cancelled() {
                return Err("CANCELLED: solid extraction was cancelled".to_string());
            }
        }
    }

    /// Cancels an in-progress solid extraction and waits for its worker.
    ///
    /// Completed cache pages stay on disk for readers while the source lives
    /// (for example after a successful pass); the source drop removes the
    /// extracted files. A cancelled/failed pass removes its partial files.
    pub fn cancel_solid_extraction(&self) {
        let Ok(mut job_slot) = self.job.lock() else {
            return;
        };
        let Some(job) = job_slot.as_mut() else {
            return;
        };
        let running = job
            .state
            .inner
            .lock()
            .map(|inner| inner.running)
            .unwrap_or(false);
        if running && !job.cancel.is_cancelled() {
            job.cancel.cancel();
        }
        if let Some(join) = job.join.take() {
            let _ = join.join();
        }
        // Only a cancelled/failed pass discards the cache here. Normal
        // completion keeps the published pages readable.
        if job.cancel.is_cancelled()
            || job
                .state
                .inner
                .lock()
                .map(|inner| inner.error.is_some())
                .unwrap_or(false)
        {
            remove_cache_files(&job.cache_dir);
        }
    }
}

impl Drop for CbrPageSource {
    fn drop(&mut self) {
        self.cancel_solid_extraction();
        if let Ok(mut job_slot) = self.job.lock() {
            if let Some(job) = job_slot.take() {
                remove_cache_files(&job.cache_dir);
            }
        }
    }
}

fn archive_is_solid(archive: &rars::Archive) -> bool {
    match archive {
        rars::Archive::Rar13(a) => a.main.is_solid(),
        rars::Archive::Rar15To40(a) => a.main.is_solid() || archive.members().any(|m| m.is_solid()),
        rars::Archive::Rar50Plus(a) => a.main.is_solid() || archive.members().any(|m| m.is_solid()),
        _ => false,
    }
}

fn page_file_name(index: usize) -> String {
    format!("page-{index:08}.img")
}

fn remove_cache_files(dir: &Path) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if name.starts_with("page-") || name.starts_with(".page-") {
            let _ = std::fs::remove_file(path);
        }
    }
}

#[cfg(unix)]
fn available_bytes(path: &Path) -> Option<u64> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    #[repr(C)]
    struct StatVfs {
        f_bsize: u64,
        f_frsize: u64,
        f_blocks: u64,
        f_bfree: u64,
        f_bavail: u64,
        f_files: u64,
        f_ffree: u64,
        f_favail: u64,
        f_fsid: u64,
        f_flag: u64,
        f_namemax: u64,
        _reserved: [u64; 6],
    }
    extern "C" {
        fn statvfs(path: *const std::os::raw::c_char, buf: *mut StatVfs) -> std::os::raw::c_int;
    }
    let c_path = CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut stat = std::mem::MaybeUninit::<StatVfs>::zeroed();
    // SAFETY: c_path is NUL-terminated and stat points to writable memory.
    let rc = unsafe { statvfs(c_path.as_ptr(), stat.as_mut_ptr()) };
    if rc != 0 {
        return None;
    }
    // SAFETY: statvfs succeeded and initialized the struct.
    let stat = unsafe { stat.assume_init() };
    let block = if stat.f_frsize > 0 {
        stat.f_frsize
    } else {
        stat.f_bsize
    };
    Some(block.saturating_mul(stat.f_bavail))
}

#[cfg(not(unix))]
fn available_bytes(_path: &Path) -> Option<u64> {
    None
}

struct CacheWriter {
    file: File,
    expected: u64,
    written: Arc<AtomicU64>,
    used: Arc<AtomicU64>,
    quota: u64,
    quota_hit: Arc<AtomicBool>,
    page_limit_hit: Arc<AtomicBool>,
}

impl Write for CacheWriter {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        let len = buf.len() as u64;
        let next_written = self.written.load(Ordering::Relaxed).saturating_add(len);
        if next_written > self.expected || next_written > MAX_LAZY_PAGE_BYTES {
            self.page_limit_hit.store(true, Ordering::Relaxed);
            return Err(std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                "comic page exceeds declared/output limit",
            ));
        }
        let next_used = self.used.load(Ordering::Relaxed).saturating_add(len);
        if next_used > self.quota {
            self.quota_hit.store(true, Ordering::Relaxed);
            return Err(std::io::Error::other("comic cache quota exceeded"));
        }
        let n = self.file.write(buf)?;
        if n > 0 {
            self.used.fetch_add(n as u64, Ordering::Relaxed);
            self.written.fetch_add(n as u64, Ordering::Relaxed);
        }
        Ok(n)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.file.flush()
    }
}

#[allow(clippy::too_many_arguments)]
fn run_solid_extraction(
    archive: Arc<rars::Archive>,
    scratch: Option<rars::Rar50Scratch>,
    pages: Vec<CbrPageEntry>,
    cache_dir: PathBuf,
    cache_quota_bytes: u64,
    declared_total: u64,
    cancel: rars::ReadCancellation,
    state: Arc<SolidState>,
) {
    let page_by_member: HashMap<usize, usize> = pages
        .iter()
        .enumerate()
        .map(|(page_index, page)| (page.member_index, page_index))
        .collect();
    let archive_solid = archive_is_solid(&archive);
    let used = Arc::new(AtomicU64::new(0));
    let quota_hit = Arc::new(AtomicBool::new(false));
    let page_limit_hit = Arc::new(AtomicBool::new(false));
    let mut pending: Option<(usize, PathBuf, Arc<AtomicU64>)> = None;
    let mut next_member_index = 0usize;

    let mut options = rars::ArchiveReadOptions::new()
        .with_cancellation(&cancel)
        .with_max_reader_workspace_bytes(MAX_RAR_WORKSPACE_BYTES)
        .with_max_member_output_bytes(MAX_LAZY_PAGE_BYTES)
        .with_rar50_dictionary_size_limit(MAX_RAR_DICTIONARY_BYTES)
        .with_rar50_buffered_decode_limit(MAX_RAR5_BUFFERED_DECODE_BYTES)
        .with_max_total_output_bytes(declared_total.max(1));
    if let Some(scratch) = &scratch {
        options = options.with_rar50_scratch(scratch);
    }

    let result = archive.extract_with_control(options, |member| {
        let current = next_member_index;
        next_member_index += 1;
        // Reaching the next callback proves the previous member finished.
        if let Some((page_index, part_path, written)) = pending.take() {
            if written.load(Ordering::Relaxed) != pages[page_index].unpacked_size {
                return Err(rars::Error::WriterFailure(
                    "cached page size did not match declared size",
                ));
            }
            let final_path = cache_dir.join(page_file_name(page_index));
            std::fs::rename(&part_path, &final_path).map_err(|e| {
                rars::Error::from(std::io::Error::other(format!(
                    "cannot publish cached page: {e}"
                )))
            })?;
            if let Ok(mut inner) = state.inner.lock() {
                inner.ready[page_index] = true;
                inner.completed = inner.completed.saturating_add(1);
            }
            state.cv.notify_all();
        }
        if member.meta.is_directory || member.meta.is_redirection {
            return Ok(rars::ExtractionDecision::Skip);
        }
        if let Some(&page_index) = page_by_member.get(&current) {
            let part_path = cache_dir.join(format!(".page-{page_index:08}.part"));
            let _ = std::fs::remove_file(&part_path);
            let file = File::create(&part_path).map_err(|e| {
                rars::Error::from(std::io::Error::other(format!(
                    "cannot create cached page: {e}"
                )))
            })?;
            let written = Arc::new(AtomicU64::new(0));
            let writer = CacheWriter {
                file,
                expected: pages[page_index].unpacked_size,
                written: Arc::clone(&written),
                used: Arc::clone(&used),
                quota: cache_quota_bytes,
                quota_hit: Arc::clone(&quota_hit),
                page_limit_hit: Arc::clone(&page_limit_hit),
            };
            pending = Some((page_index, part_path, written));
            Ok(rars::ExtractionDecision::Extract(Box::new(writer)))
        } else if member.is_solid() || archive_solid {
            // Solid history cannot be skipped; decode into a sink.
            Ok(rars::ExtractionDecision::Extract(Box::new(std::io::sink())))
        } else {
            Ok(rars::ExtractionDecision::Skip)
        }
    });

    let outcome: Result<(), String> = match result {
        Ok(_) => {
            let mut publish_error = None;
            if let Some((page_index, part_path, written)) = pending.take() {
                if written.load(Ordering::Relaxed) != pages[page_index].unpacked_size {
                    publish_error = Some(
                        "INVALID_ARCHIVE: cached page size did not match declared size".to_string(),
                    );
                } else {
                    let final_path = cache_dir.join(page_file_name(page_index));
                    if let Err(e) = std::fs::rename(&part_path, &final_path) {
                        publish_error = Some(format!(
                            "LIMIT_STORAGE: cannot publish cached page: {e}; free space or convert the archive to CBZ"
                        ));
                    } else {
                        if let Ok(mut inner) = state.inner.lock() {
                            inner.ready[page_index] = true;
                            inner.completed = inner.completed.saturating_add(1);
                        }
                        state.cv.notify_all();
                    }
                }
            }
            if let Some(error) = publish_error {
                Err(error)
            } else if cancel.is_cancelled() {
                Err("CANCELLED: solid extraction was cancelled".to_string())
            } else {
                Ok(())
            }
        }
        Err(error) => {
            if cancel.is_cancelled() || error.kind() == rars::ErrorKind::Cancelled {
                Err("CANCELLED: solid extraction was cancelled".to_string())
            } else if page_limit_hit.load(Ordering::Relaxed) {
                Err(format!(
                    "LIMIT_PAGE: solid comic page exceeds the {} MB page limit",
                    MAX_LAZY_PAGE_BYTES / (1024 * 1024)
                ))
            } else if quota_hit.load(Ordering::Relaxed) {
                Err(format!(
                    "LIMIT_STORAGE: solid comic pages exceed the {} MB cache quota; free space or convert the archive to CBZ",
                    cache_quota_bytes / (1024 * 1024)
                ))
            } else {
                Err(map_rars_error(&error, "extracting solid archive"))
            }
        }
    };

    let failed = outcome.is_err();
    if let Ok(mut inner) = state.inner.lock() {
        inner.running = false;
        inner.error = outcome.err();
    }
    state.cv.notify_all();
    if failed || cancel.is_cancelled() {
        // Publish the terminal state first so blocked/subsequent readers see
        // the real failure instead of racing file removal.
        remove_cache_files(&cache_dir);
    }
}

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

fn map_rars_error(error: &rars::Error, context: &str) -> String {
    match error.kind() {
        rars::ErrorKind::Cancelled => format!("CANCELLED: {context}: {error}"),
        rars::ErrorKind::PasswordRequired | rars::ErrorKind::BadPassword => {
            format!("PASSWORD_REQUIRED: {context}: {error}")
        }
        rars::ErrorKind::ResourceLimit => {
            let text = error.to_string().to_lowercase();
            let kind = if text.contains("output")
                || text.contains("member size")
                || text.contains("unpacked")
            {
                "LIMIT_PAGE"
            } else if text.contains("header") || text.contains("archive") {
                "LIMIT_ARCHIVE"
            } else {
                "LIMIT_WORKSPACE"
            };
            format!("{kind}: {context}: {error}")
        }
        rars::ErrorKind::InvalidArchive
        | rars::ErrorKind::UnsupportedFormat
        | rars::ErrorKind::UnsupportedFeature
        | rars::ErrorKind::ChecksumMismatch
        | rars::ErrorKind::UnsafePath
        | rars::ErrorKind::DuplicateEntry
        | rars::ErrorKind::WriterFailure => {
            format!("INVALID_ARCHIVE: {context}: {error}")
        }
        rars::ErrorKind::Io => {
            let text = error.to_string().to_lowercase();
            if text.contains("no space left")
                || text.contains("os error 28")
                || text.contains("enospc")
                || text.contains("disk full")
            {
                format!(
                    "LIMIT_STORAGE: {context}: not enough free storage; free space or convert the archive to CBZ: {error}"
                )
            } else {
                format!("LIMIT_STORAGE: {context}: {error}")
            }
        }
        _ => format!("COMIC_ERROR: {context}: {error}"),
    }
}

/// True when `name` ends in a recognised image extension (case-insensitive).
///
/// A port of `DocumentParser._isImage`: a bare `lower.endsWith(ext)` per
/// extension, so `.svg`, `.tiff` and extension-less names are not pages.
pub fn is_image_entry(name: &str) -> bool {
    let lower = name.to_lowercase();
    IMAGE_EXTS.iter().any(|ext| lower.ends_with(ext))
}

/// The entry's file name without its extension (a port of
/// `DocumentParser._filenameWithoutExtension`: splits on `/` only, strips at
/// the last `.` when it is not the first char).
pub fn filename_without_extension(path: &str) -> String {
    let name = path.rsplit('/').next().unwrap_or(path);
    match name.rfind('.') {
        Some(dot) if dot > 0 => name[..dot].to_string(),
        _ => name.to_string(),
    }
}

/// Parses a CBZ file into natural-sorted pages (the `parse_cbz` behind the
/// FFI).
///
/// Error strings match `DocumentParser._parseComicBook`'s `FormatException`
/// messages verbatim so the Dart adapter can translate them back.
pub fn parse_cbz(path: &str) -> Result<ParsedComicDto, String> {
    let archive = EpubArchive::open_comic(path).map_err(|e| e.to_string())?;
    let mut names: Vec<String> = archive
        .entry_names()
        .iter()
        .filter(|name| is_image_entry(name))
        .cloned()
        .collect();
    // Natural sort: "page2.png" before "page10.png" (Review Focus #3).
    names.sort_by(|a, b| natural_compare(a, b));
    let mut entries: Vec<(String, Vec<u8>)> = Vec::with_capacity(names.len());
    let mut total: u128 = 0;
    for name in names {
        let bytes = archive
            .read(&name)
            .ok_or_else(|| format!("Entry not found: {name}"))?;
        total += bytes.len() as u128;
        if total > MAX_DECOMPRESSED_BYTES {
            return Err("Archive decompressed size exceeds 512 MB".to_string());
        }
        entries.push((name, bytes));
    }
    assemble_comic_pages(entries)
}

/// Parses a CBR file into natural-sorted pages (the `parse_cbr` behind the
/// FFI).
///
/// Listing and extraction run through the [`rars`] crate; the Dart `rar`
/// plugin is never touched from this path. Error strings match
/// `DocumentParser._parseComicBook`'s CBR `FormatException` messages verbatim
/// so the Dart adapter can translate them back: an unreadable or
/// non-RAR file is "Not a valid CBR/RAR archive" (Dart's
/// `_prepareCbrOnMainIsolate` maps every list failure there, including a
/// missing file whose length check already fell through), an undecodable
/// member is "Failed to extract CBR archive", and the size guards mirror
/// `maxComicCompressedBytes` / `assertDecompressedTotal`.
pub fn parse_cbr(path: &str) -> Result<ParsedComicDto, String> {
    if let Ok(meta) = std::fs::metadata(path) {
        if meta.len() > MAX_COMIC_COMPRESSED_BYTES {
            return Err("CBR file too large (limit 500 MB)".to_string());
        }
    }
    let parse_options = rars::ArchiveReadOptions::new()
        .with_max_header_count(MAX_RAR_HEADER_COUNT)
        .with_max_header_bytes(MAX_RAR_HEADER_BYTES);
    let archive = rars::ArchiveReader::read_path_with_options(path, parse_options)
        .map_err(|_| "Not a valid CBR/RAR archive".to_string())?;
    let mut names: Vec<String> = Vec::new();
    let mut total: u128 = 0;
    for member in archive.members() {
        if member.meta.is_directory || member.meta.is_redirection {
            continue;
        }
        let name = member.meta.name_lossy();
        if !is_image_entry(&name) {
            continue;
        }
        total += member.meta.unpacked_size as u128;
        if total > MAX_DECOMPRESSED_BYTES {
            return Err("Archive decompressed size exceeds 512 MB".to_string());
        }
        names.push(name);
    }
    // Natural sort: "page2.png" before "page10.png" (Review Focus #3).
    names.sort_by(|a, b| natural_compare(a, b));
    let mut entries: Vec<(String, Vec<u8>)> = Vec::with_capacity(names.len());
    let mut read_total: u128 = 0;
    for name in names {
        let options = rars::ArchiveReadOptions::new()
            .with_max_header_count(MAX_RAR_HEADER_COUNT)
            .with_max_header_bytes(MAX_RAR_HEADER_BYTES)
            .with_max_reader_workspace_bytes(MAX_RAR_WORKSPACE_BYTES)
            .with_max_member_output_bytes(MAX_LAZY_PAGE_BYTES)
            .with_max_total_output_bytes(MAX_LAZY_PAGE_BYTES)
            .with_rar50_dictionary_size_limit(MAX_RAR_DICTIONARY_BYTES)
            .with_rar50_buffered_decode_limit(MAX_RAR5_BUFFERED_DECODE_BYTES);
        let bytes = archive
            .read_member_with_options(name.as_bytes(), options)
            .map_err(|_| format!("Failed to extract CBR archive: {name}"))?
            .ok_or_else(|| format!("Entry not found: {name}"))?;
        read_total += bytes.len() as u128;
        if read_total > MAX_DECOMPRESSED_BYTES {
            return Err("Archive decompressed size exceeds 512 MB".to_string());
        }
        entries.push((name, bytes));
    }
    assemble_comic_pages(entries)
}

/// Assembles natural-sorted comic pages from `(entry_name, bytes)` pairs.
///
/// The shared tail behind [`parse_cbz`] and [`parse_cbr`]: non-image entries
/// are dropped, the rest are natural-sorted, each becomes a page titled by
/// its filename stem, and the first page's bytes double as the cover
/// (un-downscaled, matching Dart's `_parseComicBook` on the parse path).
/// Errors when no image entry survives, with Dart's verbatim message.
pub fn assemble_comic_pages(mut entries: Vec<(String, Vec<u8>)>) -> Result<ParsedComicDto, String> {
    entries.retain(|(name, _)| is_image_entry(name));
    entries.sort_by(|a, b| natural_compare(&a.0, &b.0));
    if entries.is_empty() {
        return Err("No images found in comic archive".to_string());
    }

    let mut pages = Vec::with_capacity(entries.len());
    for (index, (name, bytes)) in entries.into_iter().enumerate() {
        let (width, height) = decode_image_dimensions(&bytes);
        let stem = filename_without_extension(&name);
        let title = if stem.is_empty() {
            format!("Page {}", index + 1)
        } else {
            stem
        };
        pages.push(ComicPageDto {
            title,
            entry_name: name,
            image_bytes: bytes,
            width,
            height,
        });
    }
    let cover_bytes = pages[0].image_bytes.clone();
    Ok(ParsedComicDto { pages, cover_bytes })
}

/// Extracts CBZ metadata (the `extract_metadata_cbz` behind the FFI).
///
/// Mirrors `DocumentParser._extractCbzMetadata`
/// (`lib/services/document_parser.dart`): image entries are natural-sorted and
/// only the first page's bytes are read as the (un-downscaled) cover — the
/// Dart adapter downscales it, exactly like the Dart metadata path. The title
/// is filename-derived and the series comes from the file name. Error strings
/// match Dart's `FormatException` messages verbatim so the Dart adapter can
/// translate them back.
pub fn extract_metadata_cbz(path: &str) -> Result<MetadataDto, String> {
    let source = CbzPageSource::open(path)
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

/// Extracts CBR metadata (the `extract_metadata_cbr` behind the FFI).
///
/// Non-solid archives read only page 0 as the cover. Solid archives read page
/// 0 only when declared decoded predecessors fit within
/// [`MAX_SOLID_COVER_PREDECESSOR_BYTES`]; larger solid archives, or bounded
/// reads that hit a scan-budget resource limit, return no cover and defer it
/// to open-time backfill. The title is filename-derived and the series comes
/// from the file name; I/O failures stay transient for retry.
pub fn extract_metadata_cbr(path: &str) -> Result<MetadataDto, String> {
    let source = CbrPageSource::open_for_metadata(path)
        .map_err(|e| e.strip_prefix("NOT_FOUND: ").unwrap_or(&e).to_string())?;
    let cover_bytes = source.read_cover_for_scan(MAX_SOLID_COVER_PREDECESSOR_BYTES)?;
    let (series_name, series_index) = filename::parse_comic_series(path);
    Ok(MetadataDto {
        title: filename::title_from_filename(path),
        series_name,
        series_index,
        cover_bytes,
        ..Default::default()
    })
}

/// Reads width/height from common image headers (PNG/JPEG/GIF/BMP/WebP/SVG).
///
/// A port of `DocumentParser._decodeImageDimensions`: falls back to `(0, 0)`
/// on failure, which callers treat as "unknown".
pub fn decode_image_dimensions(bytes: &[u8]) -> (u32, u32) {
    if bytes.len() >= 24
        && bytes[0] == 0x89
        && bytes[1] == 0x50
        && bytes[2] == 0x4E
        && bytes[3] == 0x47
    {
        // PNG: width at offset 16, height at offset 20 (big-endian uint32).
        let w = u32::from_be_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]);
        let h = u32::from_be_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]);
        return (w, h);
    }
    if bytes.len() >= 10 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 {
        // GIF: logical screen width/height, little-endian uint16 at 6/8.
        let w = u16::from_le_bytes([bytes[6], bytes[7]]) as u32;
        let h = u16::from_le_bytes([bytes[8], bytes[9]]) as u32;
        return (w, h);
    }
    if bytes.len() >= 26 && bytes[0] == 0x42 && bytes[1] == 0x4D {
        // BMP: int32 LE width at 18, height at 22 (may be negative top-down).
        let w = i32::from_le_bytes([bytes[18], bytes[19], bytes[20], bytes[21]]).unsigned_abs();
        let h = i32::from_le_bytes([bytes[22], bytes[23], bytes[24], bytes[25]]).unsigned_abs();
        return (w, h);
    }
    if bytes.len() >= 30
        && bytes[0] == 0x52
        && bytes[1] == 0x49
        && bytes[2] == 0x46
        && bytes[3] == 0x46
        && bytes[8] == 0x57
        && bytes[9] == 0x45
        && bytes[10] == 0x42
        && bytes[11] == 0x50
    {
        // WebP: RIFF container; parse the first chunk's canvas size.
        let fourcc = &bytes[12..16];
        if fourcc == b"VP8X" {
            let w = 1 + (bytes[24] as u32 | ((bytes[25] as u32) << 8) | ((bytes[26] as u32) << 16));
            let h = 1 + (bytes[27] as u32 | ((bytes[28] as u32) << 8) | ((bytes[29] as u32) << 16));
            return (w, h);
        }
        if fourcc == b"VP8L" {
            let (b0, b1, b2, b3) = (
                bytes[21] as u32,
                bytes[22] as u32,
                bytes[23] as u32,
                bytes[24] as u32,
            );
            let w = 1 + (((b1 & 0x3F) << 8) | b0);
            let h = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6));
            return (w, h);
        }
        if fourcc == b"VP8 " {
            let w = (bytes[26] as u32 | ((bytes[27] as u32) << 8)) & 0x3FFF;
            let h = (bytes[28] as u32 | ((bytes[29] as u32) << 8)) & 0x3FFF;
            return (w, h);
        }
    }
    if looks_like_svg(bytes) {
        let (w, h) = decode_svg_dimensions(bytes);
        if w > 0 && h > 0 {
            return (w, h);
        }
    }
    if bytes.len() >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
        // JPEG: scan for SOF0–SOF15 marker (0xFFC0–0xFFCF).
        let mut i = 2usize;
        while i + 9 < bytes.len() {
            if bytes[i] != 0xFF {
                i += 1;
                continue;
            }
            let marker = bytes[i + 1];
            if (0xC0..=0xCF).contains(&marker) && marker != 0xC4 && marker != 0xC8 && marker != 0xCC
            {
                let h = ((bytes[i + 5] as u32) << 8) | bytes[i + 6] as u32;
                let w = ((bytes[i + 7] as u32) << 8) | bytes[i + 8] as u32;
                return (w, h);
            }
            let len = ((bytes[i + 2] as usize) << 8) | bytes[i + 3] as usize;
            i += 2 + len;
        }
    }
    (0, 0)
}

/// True when the bytes open as XML/SVG, ignoring a UTF-8 BOM and whitespace
/// (a port of `DocumentParser._looksLikeSvg`, first 64 bytes only).
fn looks_like_svg(bytes: &[u8]) -> bool {
    for &b in bytes.iter().take(64) {
        if b == 0x3C {
            return true; // '<'
        }
        if !matches!(b, 0x20 | 0x09 | 0x0A | 0x0D | 0xEF | 0xBB | 0xBF) {
            return false;
        }
    }
    false
}

fn viewbox_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r#"viewBox\s*=\s*["']([^"']+)["']"#).expect("viewBox regex"))
}

fn svg_width_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    // Dart's `\d` is ASCII-only, hence `[0-9]` (see `txt.rs`).
    RE.get_or_init(|| {
        // `\b` matches after the hyphen in `stroke-width`/`data-width`, so
        // require a non-name, non-hyphen character before `width`.
        Regex::new(r#"(?:^|[^-\w])width\s*=\s*["']([0-9.]+)"#).expect("svg width regex")
    })
}

fn svg_height_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?:^|[^-\w])height\s*=\s*["']([0-9.]+)"#).expect("svg height regex")
    })
}

/// Parses an SVG dimension the way Dart's `double.tryParse` does: finite,
/// positive, rounded half away from zero. `None` when absent or unusable.
fn parse_svg_number(raw: &str) -> Option<u32> {
    let value: f64 = raw.parse().ok()?;
    if !value.is_finite() || value <= 0.0 {
        return None;
    }
    Some(value.round() as u32)
}

/// Best-effort SVG dimensions from `viewBox`, then `width`/`height` (a port
/// of `DocumentParser._decodeSvgDimensions`, first 8192 bytes only).
fn decode_svg_dimensions(bytes: &[u8]) -> (u32, u32) {
    const LIMIT: usize = 8192;
    let end = bytes.len().min(LIMIT);
    // `utf8.decode(allowMalformed: true)`: undecodable bytes become U+FFFD.
    let text = String::from_utf8_lossy(&bytes[..end]);

    if let Some(caps) = viewbox_re().captures(&text) {
        let parts: Vec<&str> = caps[1]
            .split(|c: char| c == ',' || c.is_whitespace())
            .filter(|part| !part.is_empty())
            .collect();
        if parts.len() == 4 {
            if let (Some(w), Some(h)) = (parse_svg_number(parts[2]), parse_svg_number(parts[3])) {
                return (w, h);
            }
        }
    }
    let w = svg_width_re()
        .captures(&text)
        .and_then(|caps| parse_svg_number(&caps[1]));
    let h = svg_height_re()
        .captures(&text)
        .and_then(|caps| parse_svg_number(&caps[1]));
    match (w, h) {
        (Some(w), Some(h)) => (w, h),
        _ => (0, 0),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn natural_order_puts_page2_before_page10() {
        let mut names = vec![
            "page10.png".to_string(),
            "page2.png".to_string(),
            "page1.png".to_string(),
        ];
        names.sort_by(|a, b| natural_compare(a, b));
        assert_eq!(names, vec!["page1.png", "page2.png", "page10.png"]);
    }

    #[test]
    fn filename_stem_strips_dirs_and_extension() {
        assert_eq!(filename_without_extension("pages/page2.png"), "page2");
        assert_eq!(filename_without_extension("page2.png"), "page2");
        assert_eq!(filename_without_extension("noext"), "noext");
    }

    #[test]
    fn svg_dimensions_prefer_view_box() {
        let svg = br#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 150" width="300" height="150"></svg>"#;
        assert_eq!(decode_image_dimensions(svg), (300, 150));
    }

    #[test]
    fn jpeg_sof_marker_gives_dimensions() {
        // SOI + APP0 (length 16) + SOF0 8x6.
        let mut jpeg = vec![
            0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, b'J', b'F', b'I', b'F', 0x00, 0x01, 0x01, 0x00,
            0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x06, 0x00,
            0x08, 0x01, 0x01, 0x11, 0x00,
        ];
        assert_eq!(decode_image_dimensions(&jpeg), (8, 6));
        // Truncated SOF with no room for dimensions: unknown, not a panic.
        jpeg.truncate(24);
        assert_eq!(decode_image_dimensions(&jpeg), (0, 0));
    }

    #[test]
    fn webp_vp8x_gives_canvas_size() {
        let mut webp = vec![0u8; 30];
        webp[0..4].copy_from_slice(b"RIFF");
        webp[8..12].copy_from_slice(b"WEBP");
        webp[12..16].copy_from_slice(b"VP8X");
        // width - 1 = 7, height - 1 = 5 (24-bit LE at 24/27).
        webp[24] = 7;
        webp[27] = 5;
        assert_eq!(decode_image_dimensions(&webp), (8, 6));
    }

    /// Minimal PNG bytes with the given IHDR size (header sniffing only reads
    /// the IHDR; no CRC needed for [`decode_image_dimensions`]).
    fn png_bytes(width: u32, height: u32) -> Vec<u8> {
        let mut out = vec![
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48,
            0x44, 0x52,
        ];
        out.extend_from_slice(&width.to_be_bytes());
        out.extend_from_slice(&height.to_be_bytes());
        out
    }

    #[test]
    fn assemble_filters_and_natural_sorts() {
        let parsed = assemble_comic_pages(vec![
            ("page10.png".to_string(), png_bytes(6, 8)),
            ("notes.txt".to_string(), b"Not a page.\n".to_vec()),
            ("page2.png".to_string(), png_bytes(8, 6)),
            ("page1.png".to_string(), png_bytes(4, 4)),
        ])
        .expect("assembly succeeds");
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| p.entry_name.as_str())
                .collect::<Vec<_>>(),
            ["page1.png", "page2.png", "page10.png"]
        );
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| (p.width, p.height))
                .collect::<Vec<_>>(),
            [(4, 4), (8, 6), (6, 8)]
        );
        assert_eq!(parsed.cover_bytes, parsed.pages[0].image_bytes);
    }

    #[test]
    fn assemble_rejects_empty() {
        let err = assemble_comic_pages(vec![("notes.txt".to_string(), b"Not a page.\n".to_vec())])
            .expect_err("no images must fail");
        assert_eq!(err, "No images found in comic archive");
    }

    #[test]
    fn cbr_round_trip_through_rars_writer() {
        let path = write_test_cbr(&[
            ("page10.png", &png_bytes(6, 8)),
            ("notes.txt", b"Not a page.\n"),
            ("page2.png", &png_bytes(8, 6)),
            ("page1.png", &png_bytes(4, 4)),
        ]);
        let parsed = parse_cbr(&path).expect("CBR parses");
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| p.entry_name.as_str())
                .collect::<Vec<_>>(),
            ["page1.png", "page2.png", "page10.png"]
        );
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| (p.width, p.height))
                .collect::<Vec<_>>(),
            [(4, 4), (8, 6), (6, 8)]
        );
        assert_eq!(parsed.cover_bytes, parsed.pages[0].image_bytes);
        std::fs::remove_file(&path).ok();
    }

    #[test]
    fn cbr_committed_fixture_shape() {
        // The checked-in `mini.cbr` (written by
        // `rust/examples/build_cbr_fixture.rs`): guards against fixture rot.
        let path = format!(
            "{}/../test/fixtures/epub/mini.cbr",
            env!("CARGO_MANIFEST_DIR")
        );
        let parsed = parse_cbr(&path).expect("mini.cbr parses");
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| p.entry_name.as_str())
                .collect::<Vec<_>>(),
            ["page1.png", "page2.png", "page10.png"]
        );
        assert_eq!(
            parsed
                .pages
                .iter()
                .map(|p| (p.width, p.height))
                .collect::<Vec<_>>(),
            [(4, 4), (8, 6), (6, 8)]
        );
        assert_eq!(parsed.cover_bytes, parsed.pages[0].image_bytes);
    }

    #[test]
    fn cbr_rejects_garbage_and_empty() {
        let dir = std::env::temp_dir();
        let garbage = dir.join("burrow_cbr_garbage_test.cbr");
        std::fs::write(&garbage, [1u8, 2, 3, 4, 5]).unwrap();
        assert_eq!(
            parse_cbr(garbage.to_str().unwrap()).unwrap_err(),
            "Not a valid CBR/RAR archive"
        );
        std::fs::remove_file(&garbage).ok();

        let path = write_test_cbr(&[("notes.txt", b"Not a page.\n")]);
        assert_eq!(
            parse_cbr(&path).unwrap_err(),
            "No images found in comic archive"
        );
        std::fs::remove_file(&path).ok();
    }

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
        assert!(
            err.starts_with("INVALID_ARCHIVE: reading page page1.png"),
            "{err}"
        );
        assert!(!err.contains("Not a valid CBR"));
    }

    #[test]
    fn scan_cover_outcome_keeps_non_resource_errors() {
        let bad = rars::Error::InvalidHeader("bad page data");
        let err = scan_cover_read_outcome(Err(bad), "reading page page1.png").unwrap_err();
        assert!(
            err.starts_with("INVALID_ARCHIVE: reading page page1.png"),
            "{err}"
        );
    }

    #[test]
    fn scan_cover_real_bounded_read_reaches_resource_limit_deferral() {
        let page = png_bytes(4, 4);
        let path = write_test_cbr_with_solid(&[("page1.png", &page)], true);
        let source = CbrPageSource::open(&path, None).expect("solid CBR opens");
        let entry = source.pages[0].clone();
        let options = source.read_options(Some(1));
        let err = source
            .archive
            .read_member_at_with_options(entry.member_index, options)
            .expect_err("tiny total-output budget must fail");
        assert_eq!(err.kind(), rars::ErrorKind::ResourceLimit);
        assert_eq!(
            source
                .read_solid_cover_with_total_limit(&entry, 1)
                .expect("resource limit defers cover"),
            None
        );
        std::fs::remove_file(&path).ok();
    }

    /// Writes a synthetic RAR via `rars`' own writer (self-round-trip: no
    /// local RAR encoder exists) and returns the temp path.
    fn write_test_cbr(entries: &[(&str, &[u8])]) -> String {
        write_test_cbr_with_solid(entries, false)
    }

    fn write_test_cbr_with_solid(entries: &[(&str, &[u8])], solid: bool) -> String {
        let mut builder = rars::Builder::new(rars::ArchiveVersion::Rar50).solid(solid);
        for (name, data) in entries {
            builder
                .add_bytes(name.as_bytes().to_vec(), data.to_vec(), None, None)
                .expect("queue member");
        }
        let bytes = builder.to_bytes().expect("encode RAR");
        let path = std::env::temp_dir().join(format!(
            "burrow_cbr_test_{}.cbr",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::write(&path, bytes).unwrap();
        path.to_str().unwrap().to_string()
    }
}
