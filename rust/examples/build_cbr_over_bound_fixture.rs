//! Writes the committed `rust/tests/fixtures/cbr_over_bound_solid.cbr` fixture.
//!
//! This generator is separate from `build_cbr_fixture.rs` so generating the
//! solid over-bound fixture never rewrites `test/fixtures/epub/mini.cbr`.
//!
//! Run from the repository root:
//!
//! ```sh
//! cargo run --manifest-path rust/Cargo.toml --example build_cbr_over_bound_fixture
//! ```

use std::path::PathBuf;

fn chunk(tag: &[u8; 4], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    out.extend_from_slice(tag);
    out.extend_from_slice(data);
    out.extend_from_slice(&crc32(&[tag.as_slice(), data].concat()).to_be_bytes());
    out
}

fn crc32(data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &b in data {
        crc ^= b as u32;
        for _ in 0..8 {
            let mask = crc & 1;
            crc >>= 1;
            if mask != 0 {
                crc ^= 0xEDB8_8320;
            }
        }
    }
    !crc
}

fn png(width: u32, height: u32, rgb: (u8, u8, u8)) -> Vec<u8> {
    let mut raw = Vec::new();
    for _ in 0..height {
        raw.extend_from_slice(&[0]);
        for _ in 0..width {
            raw.extend_from_slice(&[rgb.0, rgb.1, rgb.2]);
        }
    }
    let stored = zlib_store(&raw);
    let mut ihdr = Vec::new();
    ihdr.extend_from_slice(&width.to_be_bytes());
    ihdr.extend_from_slice(&height.to_be_bytes());
    ihdr.extend_from_slice(&[8, 2, 0, 0, 0]);
    let mut out = b"\x89PNG\r\n\x1a\n".to_vec();
    out.extend_from_slice(&chunk(b"IHDR", &ihdr));
    out.extend_from_slice(&chunk(b"IDAT", &stored));
    out.extend_from_slice(&chunk(b"IEND", &[]));
    out
}

fn zlib_store(raw: &[u8]) -> Vec<u8> {
    let mut out = vec![0x78, 0x01];
    let mut at = 0;
    while at < raw.len() {
        let end = (at + 65535).min(raw.len());
        let piece = &raw[at..end];
        let final_block = end == raw.len();
        out.push(if final_block { 0x01 } else { 0x00 });
        out.extend_from_slice(&(piece.len() as u16).to_le_bytes());
        out.extend_from_slice(&(!piece.len() as u16).to_le_bytes());
        out.extend_from_slice(piece);
        at = end;
    }
    let adler = adler32(raw);
    out.extend_from_slice(&adler.to_be_bytes());
    out
}

fn adler32(data: &[u8]) -> u32 {
    let mut a = 1u32;
    let mut b = 0u32;
    for &byte in data {
        a = (a + byte as u32) % 65521;
        b = (b + a) % 65521;
    }
    (b << 16) | a
}

fn main() {
    let here = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let dest = here.join("tests/fixtures/cbr_over_bound_solid.cbr");
    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent).expect("create fixture directory");
    }
    let mut builder = rars::Builder::new(rars::ArchiveVersion::Rar50).solid(true);
    let members: &[(&str, Vec<u8>)] = &[
        ("page10.png", vec![0u8; (4 * 1024 * 1024) + 1]),
        ("page1.png", png(4, 4, (200, 30, 30))),
    ];
    for (name, data) in members {
        builder
            .add_bytes(name.as_bytes().to_vec(), data.clone(), None, None)
            .expect("queue member");
    }
    let bytes = builder.to_bytes().expect("encode RAR");
    std::fs::write(&dest, &bytes).expect("write cbr_over_bound_solid.cbr");
    println!("wrote {} ({} bytes)", dest.display(), bytes.len());
}
