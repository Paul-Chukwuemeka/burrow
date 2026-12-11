#!/usr/bin/env python3
"""Write an uncompressed RAR 4.x archive using stored-file entries.

No rar/unrar tool is installed and sudo is unavailable, so build the minimal
valid archive by hand. Only method 0x30 (stored) entries are used, which the
pure-Rust CBR reader in Burrow can read.
"""
from __future__ import annotations

import struct
import zlib


def rar4(entries: list[tuple[str, bytes]]) -> bytes:
    out = bytearray(b"Rar!\x1a\x07\x00")

    # MAIN_HEAD: HEAD_CRC, TYPE=0x73, FLAGS=0, HEAD_SIZE=13, HIGH_POS, RESERVED.
    main = struct.pack("<HBHHIH", 0, 0x73, 0, 13, 0, 0)
    main_crc = zlib.crc32(main[2:]) & 0xFFFF
    out += struct.pack("<H", main_crc) + main[2:]

    for filename, data in entries:
        name = filename.encode("utf-8")
        crc = zlib.crc32(data) & 0xFFFFFFFF
        head_size = 32 + len(name)
        flags = 0x8000  # LONG_BLOCK: size fields follow the base header
        # FILE_HEAD base:
        # HEAD_CRC, TYPE=0x74, FLAGS, HEAD_SIZE, PACK_SIZE, UNP_SIZE,
        # HOST_OS, FILE_CRC, MTIME, UNP_VER, METHOD, NAME_SIZE, ATTR.
        base = struct.pack(
            "<HBHHIIBIIBBHI",
            0, 0x74, flags, head_size,
            len(data), len(data),
            3, crc, 0, 20, 0x30,
            len(name), 0x20,
        )
        head_crc = zlib.crc32((base + name)[2:]) & 0xFFFF
        out += struct.pack("<H", head_crc) + base[2:] + name + data

    # ENDARC: HEAD_CRC, TYPE=0x7B, FLAGS=0x4000, HEAD_SIZE=7.
    end = struct.pack("<HBHH", 0, 0x7B, 0x4000, 7)
    end_crc = zlib.crc32(end[2:]) & 0xFFFF
    out += struct.pack("<H", end_crc) + end[2:]
    return bytes(out)
