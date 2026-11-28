#!/usr/bin/env bash
# Builds one downloadable native-library pack per ABI.
#
# The two speech libraries are left out of the APK and fetched on first neural
# use. The Rust content engine stays in the APK so reading never depends on the
# download. The small onnxruntime4j_jni wrapper stays in the APK too, so the
# Java API can still bind to its native methods.
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
apk_dir="${1:-$project_root/build/app/outputs/flutter-apk}"
out_dir="${2:-$apk_dir/engine-packs}"
version=1

mkdir -p "$out_dir"

python3 - "$apk_dir" "$out_dir" "$version" <<'PY'
import hashlib
import json
import sys
import zipfile
from pathlib import Path

apk_dir = Path(sys.argv[1])
out_dir = Path(sys.argv[2])
version = int(sys.argv[3])
libs = [
    "libsherpa-onnx-jni.so",
    "libonnxruntime.so",
]
ab_is = ["arm64-v8a", "armeabi-v7a", "x86_64"]
manifest = {"version": version, "packs": {}}

for abi in ab_is:
    apk = apk_dir / f"app-{abi}-release.apk"
    name = f"engine-pack-{abi}-v{version}.zip"
    target = out_dir / name
    source = target if target.is_file() else (apk if apk.is_file() else None)
    if source is None:
        raise SystemExit(f"missing {apk} and no existing {target}")
    prefix = f"lib/{abi}/" if source == apk else ""
    with zipfile.ZipFile(source) as archive_in:
        contents = {lib: archive_in.read(prefix + lib) for lib in libs}
    with zipfile.ZipFile(
        target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
    ) as archive:
        for lib, data in contents.items():
            archive.writestr(lib, data)
    raw = target.read_bytes()
    manifest["packs"][abi] = {
        "url": f"engine-packs/{name}",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "size": len(raw),
    }
    print(f"{name}: {len(raw) / 1048576:.1f} MB")

lines = [f"version={version}"]
for abi, info in manifest["packs"].items():
    lines.append(
        f"{abi}={info['url']}|{info['sha256']}|{info['size']}"
    )
(out_dir.parent / "engine-packs.txt").write_text("\n".join(lines) + "\n")
print(f"wrote {out_dir.parent / 'engine-packs.txt'}")
PY
