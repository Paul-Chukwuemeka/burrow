//! Small `rars` behavior and memory probe for lazy CBR work.
//!
//! Run `cargo run --release --example rars_probe -- probe` to exercise
//! indexing, early/late extraction, stored vs compressed memory, RAR5
//! streaming with a low buffered-decode limit, and scratch-backed filtered
//! decoding. Pass `.cbr` paths after `measure` to measure real archives.

use rars::{ArchiveReadOptions, EntrySource, ExtractionDecision};
use rust_lib_burrow::epub::comic::CbrPageSource;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Instant;

const MIB: u64 = 1024 * 1024;

fn peak_rss_kb() -> u64 {
    std::fs::read_to_string("/proc/self/status")
        .ok()
        .and_then(|s| {
            s.lines().find_map(|line| {
                line.strip_prefix("VmHWM:")
                    .and_then(|v| v.split_whitespace().next())
                    .and_then(|n| n.parse().ok())
            })
        })
        .unwrap_or(0)
}

fn page(tag: u8, len: usize) -> Vec<u8> {
    let mut out = Vec::with_capacity(len);
    let mut x = (tag as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ 0x1234_5678;
    for i in 0..len {
        if i % 4096 < 16 {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            out.push((x >> 24) as u8);
        } else {
            // Long runs compress well while remaining non-trivial.
            out.push(((i / 64) as u8).wrapping_add(tag));
        }
    }
    out
}

fn default_options() -> ArchiveReadOptions<'static> {
    ArchiveReadOptions::new()
        .with_max_header_count(100_000)
        .with_max_header_bytes(64 * MIB)
        .with_max_reader_workspace_bytes(64 * MIB)
        .with_max_member_output_bytes(512 * MIB)
        .with_rar50_dictionary_size_limit(64 * MIB)
        .with_rar50_buffered_decode_limit(8 * MIB)
}

fn build_rar(
    version: rars::ArchiveVersion,
    pages: &[(String, Vec<u8>)],
    store: bool,
    solid: bool,
) -> Vec<u8> {
    let mut builder = rars::Builder::new(version).store(store).solid(solid);
    if !store {
        builder = builder.compression_level(Some(1));
    }
    for (name, data) in pages {
        builder
            .add_bytes(name.as_bytes().to_vec(), data.clone(), None, None)
            .unwrap();
    }
    builder.to_bytes().unwrap()
}

fn build_filtered(payload: &[u8]) -> Vec<u8> {
    let entry = rars::rar50::ArchiveEntry::new(
        b"page1.png".to_vec(),
        EntrySource::from_bytes(std::sync::Arc::<[u8]>::from(payload.to_vec())),
    )
    .with_mtime(Some(0))
    .with_attributes(0x20)
    .with_host_os(3);
    rars::rar50::Rar50Writer::new(rars::rar50::WriterOptions::default())
        .entries([entry])
        .filter_policy(rars::rar50::FilterPolicy::explicit(
            rars::rar50::FilterKind::Delta { channels: 2 },
        ))
        .finish()
        .unwrap()
}

fn synthetic_dir() -> PathBuf {
    let dir = std::env::temp_dir().join(format!("burrow-rars-probe-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn measure_here(path: &Path, indices: &[usize], scratch: Option<&Path>) -> Result<(), String> {
    let start = Instant::now();
    let archive = rars::ArchiveReader::read_path_with_options(path, default_options())
        .map_err(|e| format!("open failed: {e}"))?;
    let open_ms = start.elapsed().as_secs_f64() * 1000.0;
    let members: Vec<String> = archive.members().map(|m| m.meta.name_lossy()).collect();
    let pages: Vec<usize> = archive
        .members()
        .enumerate()
        .filter(|(_, m)| {
            let n = m.meta.name_lossy().to_lowercase();
            !m.meta.is_directory
                && [".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"]
                    .iter()
                    .any(|ext| n.ends_with(ext))
        })
        .map(|(i, _)| i)
        .collect();
    println!(
        "MEASURE path={} file_bytes={} members={} pages={} open_ms={:.2}",
        path.display(),
        std::fs::metadata(path).map(|m| m.len()).unwrap_or(0),
        members.len(),
        pages.len(),
        open_ms
    );
    let scratch_obj = scratch.map(|dir| {
        let _ = std::fs::create_dir_all(dir);
        rars::Rar50Scratch::new(dir, 512 * MIB).with_filter_memory_limit(8 * MIB)
    });
    for &index in indices {
        let mut opts = default_options();
        if let Some(s) = &scratch_obj {
            opts = opts.with_rar50_scratch(s);
        }
        let start = Instant::now();
        let result = archive.read_member_at_with_options(index, opts);
        let ms = start.elapsed().as_secs_f64() * 1000.0;
        match result {
            Ok(Some(bytes)) => {
                println!(
                    "READ index={} bytes={} ms={:.2} peak_rss_mib={:.2}",
                    index,
                    bytes.len(),
                    ms,
                    peak_rss_kb() as f64 / 1024.0
                );
            }
            Ok(None) => return Err(format!("index {index} has no payload")),
            Err(e) => return Err(format!("index {index} failed: {e}")),
        }
    }
    if let Some(dir) = scratch {
        let leftover: Vec<_> = std::fs::read_dir(dir)
            .map(|rd| {
                rd.flatten()
                    .map(|e| e.file_name().to_string_lossy().into_owned())
                    .collect()
            })
            .unwrap_or_default();
        println!("SCRATCH dir={} leftover={:?}", dir.display(), leftover);
    }
    Ok(())
}

fn probe_here() -> Result<(), String> {
    let dir = synthetic_dir();
    let pages: Vec<(String, Vec<u8>)> = (1..=6)
        .map(|i| (format!("page{i}.png"), page(i as u8, 8 * 1024 * 1024)))
        .collect();
    let mut archive_pages = pages.clone();
    archive_pages.reverse();

    let rar4 = dir.join("stored-rar4.cbr");
    std::fs::write(
        &rar4,
        build_rar(rars::ArchiveVersion::Rar40, &archive_pages, true, false),
    )
    .map_err(|e| e.to_string())?;
    let rar5 = dir.join("compressed-rar5.cbr");
    std::fs::write(
        &rar5,
        build_rar(rars::ArchiveVersion::Rar50, &archive_pages, false, false),
    )
    .map_err(|e| e.to_string())?;
    let filtered = dir.join("filtered-rar5.cbr");
    let filtered_payload = page(42, 2 * 1024 * 1024);
    std::fs::write(&filtered, build_filtered(&filtered_payload)).map_err(|e| e.to_string())?;

    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    for path in [&rar4, &rar5] {
        let out = Command::new(&exe)
            .args(["measure-here"])
            .arg(path)
            .args(["0", "5"])
            .output()
            .map_err(|e| e.to_string())?;
        if !out.status.success() {
            return Err(String::from_utf8_lossy(&out.stderr).into_owned());
        }
        print!("{}", String::from_utf8_lossy(&out.stdout));
    }

    // Low buffered-decode limit: unfiltered compressed RAR5 transparently uses
    // streaming; filtered RAR5 needs disk scratch for the same limit.
    let archive = rars::ArchiveReader::read_path_with_options(&rar5, default_options())
        .map_err(|e| format!("open compressed failed: {e}"))?;
    let streaming_opts = default_options().with_rar50_buffered_decode_limit(1);
    let start = Instant::now();
    let bytes = archive
        .read_member_at_with_options(0, streaming_opts)
        .map_err(|e| format!("streaming compressed read failed: {e}"))?
        .ok_or("streaming read returned none")?;
    println!(
        "STREAMING compressed_low_limit=1 bytes={} ms={:.2}",
        bytes.len(),
        start.elapsed().as_secs_f64() * 1000.0
    );

    let filtered_archive =
        rars::ArchiveReader::read_path_with_options(&filtered, default_options())
            .map_err(|e| format!("open filtered failed: {e}"))?;
    let no_scratch = filtered_archive.read_member_at_with_options(0, streaming_opts);
    match no_scratch {
        Ok(Some(_)) => println!("FILTERED low_limit_no_scratch=unexpected-success"),
        Ok(None) => println!("FILTERED low_limit_no_scratch=unexpected-none"),
        Err(e) => println!(
            "FILTERED low_limit_no_scratch error_kind={:?} error={}",
            e.kind(),
            e
        ),
    }
    let scratch_dir = dir.join("scratch");
    std::fs::create_dir_all(&scratch_dir).map_err(|e| e.to_string())?;
    let scratch =
        rars::Rar50Scratch::new(&scratch_dir, 512 * MIB).with_filter_memory_limit(8 * MIB);
    let opts = default_options()
        .with_rar50_buffered_decode_limit(1)
        .with_rar50_scratch(&scratch);
    let bytes = filtered_archive
        .read_member_at_with_options(0, opts)
        .map_err(|e| format!("filtered scratch read failed: {e}"))?
        .ok_or("filtered read returned none")?;
    println!(
        "FILTERED low_limit_with_scratch bytes_match={} leftover={:?}",
        bytes == filtered_payload,
        std::fs::read_dir(&scratch_dir)
            .map(|rd| rd
                .flatten()
                .map(|e| e.file_name().to_string_lossy().into_owned())
                .collect::<Vec<_>>())
            .unwrap_or_default()
    );

    // Solid callback order equals member index order, and skipping is refused.
    let solid_pages: Vec<(String, Vec<u8>)> = pages
        .iter()
        .take(3)
        .map(|(n, d)| (n.clone(), d[..128 * 1024].to_vec()))
        .collect();
    let solid = dir.join("solid.cbr");
    std::fs::write(
        &solid,
        build_rar(rars::ArchiveVersion::Rar50, &solid_pages, false, true),
    )
    .map_err(|e| e.to_string())?;
    let archive = rars::ArchiveReader::read_path_with_options(&solid, default_options())
        .map_err(|e| format!("open solid failed: {e}"))?;
    let mut seen = Vec::new();
    let outcome = archive.extract_with_control(default_options(), |member| {
        let index = seen.len();
        let is_dir = member.meta.is_directory;
        seen.push((index, member.meta.name_lossy(), member.meta.unpacked_size));
        if is_dir {
            Ok(ExtractionDecision::Skip)
        } else {
            Ok(ExtractionDecision::Extract(Box::new(std::io::sink())))
        }
    });
    println!(
        "SOLID callback_order={:?} outcome_ok={}",
        seen,
        outcome.is_ok()
    );
    let skip_result =
        archive.extract_with_control(default_options(), |_| Ok(ExtractionDecision::Skip));
    match skip_result {
        Ok(_) => println!("SOLID skip_all=unexpected-success"),
        Err(e) => println!("SOLID skip_all error_kind={:?} error={}", e.kind(), e),
    }

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

fn dir_stats(dir: &Path) -> (u64, usize) {
    fn walk(dir: &Path, bytes: &mut u64, files: &mut usize) {
        let Ok(rd) = std::fs::read_dir(dir) else {
            return;
        };
        for entry in rd.flatten() {
            let path = entry.path();
            if path.is_dir() {
                walk(&path, bytes, files);
            } else if let Ok(meta) = entry.metadata() {
                *bytes += meta.len();
                *files += 1;
            }
        }
    }
    let mut bytes = 0;
    let mut files = 0;
    walk(dir, &mut bytes, &mut files);
    (bytes, files)
}

fn lazy_here(path: &Path, cache_root: &Path) -> Result<(), String> {
    let _ = std::fs::remove_dir_all(cache_root);
    let scratch = cache_root.join("scratch");
    std::fs::create_dir_all(&scratch).map_err(|e| e.to_string())?;
    let file_bytes = std::fs::metadata(path).map_err(|e| e.to_string())?.len();
    let start = Instant::now();
    let source = CbrPageSource::open(
        path.to_str().ok_or("non-utf8 path")?,
        Some(scratch.to_str().ok_or("non-utf8 scratch")?),
    )?;
    let open_ms = start.elapsed().as_secs_f64() * 1000.0;
    let count = source.page_count();
    if count == 0 {
        return Err("no pages".into());
    }
    println!(
        "LAZY path={} file_bytes={} pages={} solid={} declared_page_bytes={} open_ms={:.2} peak_rss_mib={:.2}",
        path.display(),
        file_bytes,
        count,
        source.is_solid(),
        source.declared_page_bytes(),
        open_ms,
        peak_rss_kb() as f64 / 1024.0
    );
    if !source.is_solid() {
        for (label, index) in [
            ("first", 0usize),
            ("early", 1.min(count - 1)),
            ("late", count - 1),
            ("random", count / 2),
        ] {
            let start = Instant::now();
            let bytes = source
                .read_page(index)
                .map_err(|e| format!("{label} page {index} failed: {e}"))?;
            println!(
                "READ label={} index={} bytes={} ms={:.2} peak_rss_mib={:.2}",
                label,
                index,
                bytes.len(),
                start.elapsed().as_secs_f64() * 1000.0,
                peak_rss_kb() as f64 / 1024.0
            );
        }
        let (scratch_bytes, scratch_files) = dir_stats(&scratch);
        let (cache_bytes, cache_files) = dir_stats(cache_root);
        println!(
            "DISK scratch_bytes={} scratch_files={} cache_bytes={} cache_files={}",
            scratch_bytes, scratch_files, cache_bytes, cache_files
        );
        Ok(())
    } else {
        let solid_dir = cache_root.join("solid");
        let quota = 2 * 1024 * 1024 * 1024u64;
        let start = Instant::now();
        source.start_solid_extraction(solid_dir.to_str().ok_or("non-utf8 solid dir")?, quota)?;
        let first_start = Instant::now();
        let first = source
            .read_solid_page(0)
            .map_err(|e| format!("solid first page failed: {e}"))?;
        let first_ms = first_start.elapsed().as_secs_f64() * 1000.0;
        let absolute_first_ms = start.elapsed().as_secs_f64() * 1000.0;
        let last_index = count - 1;
        let jump_start = Instant::now();
        let last = source
            .read_solid_page(last_index)
            .map_err(|e| format!("solid late page failed: {e}"))?;
        let jump_ms = jump_start.elapsed().as_secs_f64() * 1000.0;
        let absolute_last_ms = start.elapsed().as_secs_f64() * 1000.0;
        let cached_start = Instant::now();
        let cached = source
            .read_solid_page(0)
            .map_err(|e| format!("solid cached read failed: {e}"))?;
        let cached_ms = cached_start.elapsed().as_secs_f64() * 1000.0;
        let progress = source.solid_progress();
        let (solid_bytes, solid_files) = dir_stats(&solid_dir);
        let (scratch_bytes, scratch_files) = dir_stats(&scratch);
        println!(
            "SOLID first_index=0 first_bytes={} wait_ms={:.2} absolute_ms={:.2} late_index={} late_bytes={} jump_wait_ms={:.2} absolute_late_ms={:.2} cached_read_ms={:.2} cached_bytes={} progress_running={} progress_completed={}/{} solid_disk_bytes={} solid_disk_files={} scratch_bytes={} scratch_files={} peak_rss_mib={:.2}",
            first.len(),
            first_ms,
            absolute_first_ms,
            last_index,
            last.len(),
            jump_ms,
            absolute_last_ms,
            cached_ms,
            cached.len(),
            progress.running,
            progress.completed,
            progress.total,
            solid_bytes,
            solid_files,
            scratch_bytes,
            scratch_files,
            peak_rss_kb() as f64 / 1024.0
        );
        source.cancel_solid_extraction();
        drop(source);
        let (after_bytes, after_files) = dir_stats(cache_root);
        println!(
            "DISK after_close_bytes={} after_close_files={}",
            after_bytes, after_files
        );
        Ok(())
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let result = match args.get(1).map(String::as_str) {
        Some("probe") => probe_here(),
        Some("measure-here") => {
            let path = PathBuf::from(args.get(2).expect("archive path"));
            let indices: Vec<usize> = args[3..]
                .iter()
                .map(|s| s.parse().expect("member index"))
                .collect();
            measure_here(&path, &indices, None)
        }
        Some("measure") => {
            let path = PathBuf::from(args.get(2).expect("archive path"));
            let exe = std::env::current_exe().expect("current exe");
            let output = Command::new(exe)
                .args(["measure-here"])
                .arg(&path)
                .args(&args[3..])
                .output()
                .expect("spawn measure-here");
            if !output.status.success() {
                Err(String::from_utf8_lossy(&output.stderr).into_owned())
            } else {
                print!("{}", String::from_utf8_lossy(&output.stdout));
                Ok(())
            }
        }
        Some("make-solid") => (|| -> Result<(), String> {
            let path = PathBuf::from(args.get(2).expect("output path"));
            let pages: usize = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(60);
            let kib: usize = args.get(4).and_then(|s| s.parse().ok()).unwrap_or(512);
            let mut builder = rars::Builder::new(rars::ArchiveVersion::Rar50)
                .solid(true)
                .compression_level(Some(1));
            for i in 1..=pages {
                let data = page(i as u8, kib * 1024);
                builder
                    .add_bytes(format!("page{i}.png").into_bytes(), data, None, None)
                    .map_err(|e| e.to_string())?;
            }
            let bytes = builder.to_bytes().map_err(|e| e.to_string())?;
            std::fs::write(&path, &bytes).map_err(|e| e.to_string())?;
            println!(
                "WROTE path={} bytes={} pages={} kib_per_page={}",
                path.display(),
                bytes.len(),
                pages,
                kib
            );
            Ok(())
        })(),
        Some("lazy") => {
            let path = PathBuf::from(args.get(2).expect("archive path"));
            let cache = args
                .get(3)
                .map(PathBuf::from)
                .unwrap_or_else(|| std::env::temp_dir().join("burrow-probe-cache"));
            lazy_here(&path, &cache)
        }
        Some("scratch-read") => {
            let path = PathBuf::from(args.get(2).expect("archive path"));
            let index: usize = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(0);
            let scratch = PathBuf::from(args.get(4).expect("scratch directory"));
            measure_here(&path, &[index], Some(&scratch))
        }
        _ => {
            eprintln!(
                "usage: rars_probe probe | measure <archive> [member_index...] | scratch-read <archive> <index> <scratch_dir>"
            );
            std::process::exit(2);
        }
    };
    if let Err(error) = result {
        eprintln!("FAILED: {error}");
        std::process::exit(1);
    }
}
