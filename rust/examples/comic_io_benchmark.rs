//! Host-side archive I/O microbenchmark; excludes Flutter and image decoding.
//! Run with: cargo run --release --example comic_io_benchmark -- /path/book.cbz
use rust_lib_burrow::epub::comic::CbzPageSource;
use std::{env, time::Instant};

fn report(label: &str, samples: &mut [f64]) {
    samples.sort_by(f64::total_cmp);
    let n = samples.len();
    println!(
        "{label}: median {:.2} ms, p95 {:.2} ms (n={n})",
        samples[n / 2],
        samples[(n * 95).div_ceil(100) - 1]
    );
}

fn main() -> Result<(), String> {
    let path = env::args().nth(1).ok_or("Pass a CBZ path")?;
    let mut open = Vec::new();
    let mut first = Vec::new();
    let mut resume = Vec::new();
    for _ in 0..30 {
        let start = Instant::now();
        let source = CbzPageSource::open(&path)?;
        open.push(start.elapsed().as_secs_f64() * 1000.0);
        let count = source.page_names().len();
        let start = Instant::now();
        source.read_page(0)?;
        first.push(start.elapsed().as_secs_f64() * 1000.0);
        let start = Instant::now();
        source.read_page(count * 9 / 10)?;
        resume.push(start.elapsed().as_secs_f64() * 1000.0);
    }
    report("Open archive", &mut open);
    report("Read first page", &mut first);
    report("Read page at 90%", &mut resume);
    Ok(())
}
