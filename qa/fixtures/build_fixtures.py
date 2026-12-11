#!/usr/bin/env python3
"""Generate QA fixtures for Burrow.

Output goes to ~/.cache/burrow-qa/fixtures and is safe to delete and rebuild.
No third-party Python dependencies: EPUB/CBZ are zip archives, and PDFs are
written directly as minimal PDF 1.4 documents.
"""
from __future__ import annotations

import random
import struct
import zipfile
import zlib
from pathlib import Path

ROOT = Path.home() / ".cache" / "burrow-qa" / "fixtures"

CJK = "第一章 测试 中文 读者 书籍 内容 结束"
ARABIC = "الفصل الأول قراءة الكتاب العربي"
ACCENTS = "Café naïve résumé — ünïcödé ✓"
LOREM = (
    "This is a paragraph of readable English text used to exercise line "
    "breaking, pagination, selection, search and read aloud in Burrow. "
)


def epub(name: str, *, chapters: int = 2, title: str = "QA Book",
         author: str = "QA Author", body: str | None = None,
         with_images: bool = False, embedded_font: bool = False,
         malformed: bool = False, encrypted: bool = False,
         no_metadata: bool = False, bad_links: bool = False,
         empty_first: bool = False) -> None:
    path = ROOT / name
    container = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>'
    )
    meta = "" if no_metadata else (
        f"<dc:title>{title}</dc:title><dc:creator>{author}</dc:creator>"
        "<dc:language>en</dc:language><dc:identifier id='id'>urn:qa:"
        f"{title.replace(' ', '-')}</dc:identifier>"
    )
    manifest_items = [
        '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
        '<item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>',
    ]
    spine_items = ['<itemref idref="c1"/>']
    files: dict[str, str] = {}
    for i in range(2, chapters + 1):
        manifest_items.append(
            f'<item id="c{i}" href="chapter{i}.xhtml" '
            'media-type="application/xhtml+xml"/>'
        )
        spine_items.append(f'<itemref idref="c{i}"/>')
    if with_images:
        manifest_items.append(
            '<item id="img" href="images/art.png" media-type="image/png"/>'
        )
    if embedded_font:
        manifest_items.append(
            '<item id="font" href="fonts/qa.ttf" media-type="font/ttf"/>'
        )
    opf = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<package xmlns="http://www.idpf.org/2007/opf" version="2.0" '
        'unique-identifier="id">'
        f'<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">{meta}</metadata>'
        f'<manifest>{"".join(manifest_items)}</manifest>'
        f'<spine toc="ncx">{"".join(spine_items)}</spine></package>'
    )
    nav = ['<?xml version="1.0" encoding="UTF-8"?>'
           '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">'
           '<head/><docTitle><text>TOC</text></docTitle><navMap>']
    for i in range(1, chapters + 1):
        nav.append(
            f'<navPoint id="n{i}" playOrder="{i}"><navLabel><text>'
            f'Chapter {i}</text></navLabel><content src="chapter{i}.xhtml"/>'
            '</navPoint>'
        )
    nav.append('</navMap></ncx>')
    files["mimetype"] = "application/epub+zip"
    files["META-INF/container.xml"] = container
    files["OEBPS/content.opf"] = opf
    files["OEBPS/toc.ncx"] = "".join(nav)
    for i in range(1, chapters + 1):
        if i == 1 and empty_first:
            text = ""
        elif bad_links:
            text = '<p><a href="missing.xhtml">missing link</a></p>'
        else:
            text = (body if body else f"<p>{LOREM * 12}</p>")
            if i > 1:
                text = f"<h2>Chapter {i}</h2>" + text
        xhtml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>'
            f'Chapter {i}</title></head><body>{text}</body></html>'
        )
        files[f"OEBPS/chapter{i}.xhtml"] = xhtml
    if with_images:
        files["OEBPS/images/art.png"] = png_bytes(800, 1200)
    if embedded_font:
        files["OEBPS/fonts/qa.ttf"] = b"\x00\x01\x00\x00QA-FAKE-FONT"

    if encrypted:
        files["META-INF/encryption.xml"] = (
            '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:'
            'container:1.0"><EncodedData>'
            '<EncryptionInfo EncryptionType="http://www.idpf.org/2008/embedding" '
            'CompressionMethod="8" EncodingAlgorithm="AES-256"/>'
            '</EncodedData></encryption>'
        )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        if "mimetype" in files:
            info = zipfile.ZipInfo("mimetype")
            info.compress_type = zipfile.ZIP_STORED
            zf.writestr(info, files.pop("mimetype"))
        for rel, content in files.items():
            zf.writestr(rel, content)
    if malformed:
        data = path.read_bytes()
        path.write_bytes(data[:len(data) // 2])


def png_bytes(w: int, h: int, color: tuple[int, int, int] = (60, 90, 130)) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    raw = b"".join(
        b"\x00" + bytes(color) * w for _ in range(h)
    )
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 6))
        + chunk(b"IEND", b"")
    )


def pdf(name: str, *, pages: int = 1, with_outline: bool = False,
        mixed_sizes: bool = False, damaged: bool = False,
        encrypted: bool = False) -> None:
    """Write a minimal, valid PDF with visible text using base 14 Helvetica."""
    objects: list[bytes] = []

    def add(obj: bytes) -> int:
        objects.append(obj)
        return len(objects)

    pages_id = len(objects) + 1
    add(b"")  # placeholder for /Pages
    font_id = add(
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    )
    page_ids: list[int] = []
    content_ids: list[int] = []
    for i in range(pages):
        w, h = (612, 792) if not mixed_sizes or i % 2 == 0 else (792, 612)
        if mixed_sizes and i % 3 == 0:
            w, h = 400, 600
        text = f"QA PDF page {i + 1} - searchable text"
        stream = (
            b"BT /F1 18 Tf 72 720 Td (" + text.encode("latin-1") + b") Tj ET"
        )
        content_id = add(
            b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n"
            + stream + b"\nendstream"
        )
        content_ids.append(content_id)
        page_ids.append(add(
            f"<< /Type /Page /Parent {pages_id} 0 R /MediaBox [0 0 {w} {h}] "
            f"/Resources << /Font << /F1 {font_id} 0 R >> >> "
            f"/Contents {content_id} 0 R >>".encode()
        ))
    kids = b" ".join(f"{pid} 0 R".encode() for pid in page_ids)
    objects[pages_id - 1] = (
        b"<< /Type /Pages /Count " + str(pages).encode()
        + b" /Kids [" + kids + b"] >>"
    )
    if with_outline:
        outline_id = add(
            b"<< /Type /Outlines /First " + f"{len(objects) + 1} 0 R".encode()
            + b" /Last " + f"{len(objects) + pages} 0 R".encode() + b" >>"
        )
        outline_items = []
        for i, pid in enumerate(page_ids):
            outline_items.append(add(
                f"<< /Title (Outline page {i + 1}) /Parent {outline_id} 0 R "
                f"/Dest [{pid} 0 R /Fit] >>".encode()
            ))
        # Patch parent outline links to first/last and sibling chain.
        objects[outline_id - 1] = (
            b"<< /Type /Outlines /First " + f"{outline_items[0]} 0 R".encode()
            + b" /Last " + f"{outline_items[-1]} 0 R".encode() + b" >>"
        )
        for i, oid in enumerate(outline_items):
            prev = f" /Prev {outline_items[i - 1]} 0 R".encode() if i else b""
            nxt = (f" /Next {outline_items[i + 1]} 0 R".encode()
                   if i + 1 < len(outline_items) else b"")
            objects[oid - 1] = (
                objects[oid - 1][:-2] + prev + nxt + b" >>"
            )
    catalog_id = add(b"<< /Type /Catalog /Pages " + f"{pages_id} 0 R".encode()
                     + b" >>")
    if with_outline:
        objects[catalog_id - 1] = (
            b"<< /Type /Catalog /Pages " + f"{pages_id} 0 R".encode()
            + f" /Outlines {outline_id} 0 R >>".encode()
        )
    if encrypted:
        objects.append(b"<< /Filter /Standard /V 1 /R 2 /O () /U () /P -4 >>")
        catalog = objects[catalog_id - 1]
        objects[catalog_id - 1] = (
            catalog[:-2] + f" /Encrypt {len(objects)} 0 R >>".encode()
        )

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for i, obj in enumerate(objects, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + obj + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objects) + 1}\n".encode()
    out += b"0000000000 65535 f \n"
    for off in offsets[1:]:
        out += f"{off:010d} 00000 n \n".encode()
    out += (
        f"trailer\n<< /Size {len(objects) + 1} /Root {catalog_id} 0 R >>\n"
        f"startxref\n{xref}\n%%EOF\n"
    ).encode()
    if damaged:
        out = out[:len(out) // 2]
    (ROOT / name).write_bytes(out)


def txt(name: str, text: str, *, encoding: str = "utf-8",
        bom: bool = False) -> None:
    data = text.encode(encoding)
    if bom and encoding.lower() in ("utf-8", "utf-8-sig"):
        data = b"\xef\xbb\xbf" + data
    (ROOT / name).write_bytes(data)


def cbz(name: str, *, pages: int = 30, start: int = 1, pad: int = 0,
        mixed: bool = False, corrupt_image: bool = False,
        rtl_hint: bool = False) -> None:
    path = ROOT / name
    rng = random.Random(pages)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        if rtl_hint:
            zf.writestr("comic.xml", "<ComicInfo><Manga>Yes</Manga></ComicInfo>")
        for i in range(pages):
            n = start + i
            filename = f"page_{n:0{pad}d}.png" if pad else f"page_{n}.png"
            w, h = (600, 900) if not mixed or i % 3 else (900, 600)
            data = png_bytes(w, h, (rng.randrange(40, 220), 80, 120))
            if corrupt_image and i == pages // 2:
                data = data[:len(data) // 3]
            zf.writestr(filename, data)


def cbr(name: str, *, pages: int = 12) -> None:
    """Write an uncompressed RAR 4.x archive with stored PNG entries."""
    from rar_store import rar4

    entries = [
        (f"page_{i:03d}.png", png_bytes(400, 600)) for i in range(1, pages + 1)
    ]
    (ROOT / name).write_bytes(rar4(entries))


def other_files() -> None:
    (ROOT / "empty.epub").write_bytes(b"")
    (ROOT / "zero-byte.txt").write_bytes(b"")
    # Filled in below with a real zip payload and a misleading extension.
    (ROOT / "unsupported.docx").write_bytes(b"PK\x03\x04not-a-real-docx")
    (ROOT / ("very-long-" + "x" * 180 + ".epub")).write_bytes(b"bad")


def main() -> None:
    import shutil

    ROOT.mkdir(parents=True, exist_ok=True)

    epub("valid.epub", chapters=4, title="Valid QA Book")
    epub("images.epub", chapters=3, with_images=True, title="Image QA Book")
    epub("font.epub", chapters=2, embedded_font=True, title="Font QA Book")
    epub("long.epub", chapters=40, title="Long QA Book")
    epub("cjk.epub", chapters=3, title="中文测试书", author="测试作者",
         body=f"<p>{CJK * 8}</p>")
    epub("rtl.epub", chapters=3, title="كتاب الاختبار",
         body=f"<p>{ARABIC * 8}</p>")
    epub("accent.epub", chapters=2, title="Café naïve",
         body=f"<p>{ACCENTS * 8}</p>")
    epub("no-metadata.epub", chapters=2, no_metadata=True)
    epub("malformed.epub", chapters=2, malformed=True)
    epub("encrypted.epub", chapters=2, encrypted=True)
    epub("empty-chapter.epub", chapters=3, empty_first=True)
    epub("bad-links.epub", chapters=2, bad_links=True)
    epub("longword.epub", chapters=2,
         body="<p>" + "Supercalifragilisticexpialidocious" * 20 + "</p>")
    epub("emoji.epub", chapters=2, title="📚 Emoji Book",
         body="<p>📖 📚 ✨ reading fun 😀</p>")

    pdf("valid.pdf", pages=12, with_outline=True)
    pdf("mixed-sizes.pdf", pages=8, mixed_sizes=True)
    pdf("large.pdf", pages=500)
    pdf("image-only.pdf", pages=3)  # text present but flagged for manual scan
    pdf("damaged.pdf", pages=4, damaged=True)
    pdf("encrypted.pdf", pages=4, encrypted=True)

    txt("long.txt", (LOREM + "A very long line " * 80 + "\n") * 3000)
    txt("windows.txt", "Café windows line endings\r\nsecond line\r\n",
        encoding="cp1252")
    txt("utf8-bom.txt", "BOM text\nsecond line\n", bom=True)
    txt("empty.txt", "")

    cbz("cbz-padded.cbz", pages=200, pad=3)
    cbz("cbz-unpadded.cbz", pages=12)
    cbz("cbz-mixed.cbz", pages=15, mixed=True)
    cbz("cbz-rtl.cbz", pages=20, rtl_hint=True)
    cbz("cbz-corrupt.cbz", pages=10, corrupt_image=True)
    cbr("comic.cbr", pages=12)

    other_files()
    # Replace placeholder written above with a valid zip renamed .txt.
    with zipfile.ZipFile(ROOT / "wrong-extension.txt", "w") as zf:
        zf.writestr("book.txt", LOREM)
    print(f"fixtures written to {ROOT}: {len(list(ROOT.iterdir()))} files")


if __name__ == "__main__":
    main()
