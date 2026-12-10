#!/usr/bin/env python3
"""Small adb driver for Burrow release-gate QA.

Uses only the Python standard library and adb. Each check writes a JSON line to
results.jsonl and copies any referenced evidence into the run folder.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

PKG = "com.paulchukwuemeka.burrow"
RUN_ROOT = Path.home() / ".cache" / "burrow-qa" / "runs"
FIXTURE_ROOT = Path.home() / ".cache" / "burrow-qa" / "fixtures"
CURRENT_RUN = Path.home() / ".cache" / "burrow-qa" / "current_run"

_run: Path | None = None
_device: str | None = None
_logcat_mark: str | None = None
_logcat_file: Path | None = None


def sh(cmd: str, *, check: bool = True, timeout: int = 120,
       capture: bool = True, env: dict | None = None) -> subprocess.CompletedProcess:
    result = subprocess.run(
        cmd, shell=True, capture_output=capture, text=True, timeout=timeout,
        env=env,
    )
    if check and result.returncode != 0:
        raise RuntimeError(
            f"command failed ({result.returncode}): {cmd}\n"
            f"stdout: {result.stdout[:2000]}\nstderr: {result.stderr[:2000]}"
        )
    return result


_SHELL_PREFIXES = (
    "input ", "settings ", "wm ", "pm ", "am ", "cmd ", "dumpsys ", "svc ",
    "getprop ", "setprop ", "mkdir ", "ls ", "rm ", "cat ", "dpm ",
)



def adb(cmd: str, *, check: bool = True, timeout: int = 120,
        binary: bool = False) -> subprocess.CompletedProcess:
    if cmd.startswith(_SHELL_PREFIXES):
        cmd = "shell " + cmd
    full = f"adb {'-s ' + shlex.quote(_device) + ' ' if _device else ''}{cmd}"
    if binary:
        return subprocess.run(
            full, shell=True, capture_output=True, timeout=timeout, check=check,
        )
    return sh(full, check=check, timeout=timeout)


def init_run() -> Path:
    global _run
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    _run = RUN_ROOT / stamp
    (_run / "evidence").mkdir(parents=True, exist_ok=True)
    (_run / "results.jsonl").write_text("")
    CURRENT_RUN.write_text(str(_run) + "\n")
    return _run


def run_dir() -> Path:
    global _run
    if _run is None:
        if CURRENT_RUN.exists():
            _run = Path(CURRENT_RUN.read_text().strip())
        else:
            raise RuntimeError("run not initialised")
    return _run


def manifest(data: dict) -> None:
    path = run_dir() / "manifest.json"
    existing = json.loads(path.read_text()) if path.exists() else {}
    existing.update(data)
    path.write_text(json.dumps(existing, indent=2) + "\n")


def mark_logcat() -> None:
    global _logcat_mark, _logcat_file
    _logcat_mark = f"BURROW_QA_{int(time.time() * 1000)}"
    _logcat_file = run_dir() / "logcat.txt"
    adb(f"logcat -c", check=False)
    adb(f"logcat -v threadtime -T 1 > {shlex.quote(str(_logcat_file))}",
        check=False, timeout=5)


def dump_logcat() -> list[str]:
    if _logcat_file is None or not _logcat_file.exists():
        return []
    adb(f"logcat -v threadtime -d >> {shlex.quote(str(_logcat_file))}",
        check=False, timeout=20)
    return _logcat_file.read_text(errors="replace").splitlines()


def check(check_id: str, status: str, note: str = "",
          evidence: list[str] | None = None) -> None:
    if status not in ("pass", "fail", "blocked", "skip"):
        raise ValueError(f"bad status: {status}")
    phase = check_id.split("-")[0]
    folder = run_dir() / "evidence" / phase
    folder.mkdir(parents=True, exist_ok=True)
    copied: list[str] = []
    for item in evidence or []:
        src = Path(item)
        if not src.exists():
            continue
        dst = folder / src.name
        if src.resolve() != dst.resolve():
            shutil.copy2(src, dst)
        copied.append(str(dst.relative_to(run_dir())))
    row = {
        "id": check_id,
        "status": status,
        "note": note,
        "device": _device,
        "ts": datetime.now(timezone.utc).isoformat(),
        "evidence": copied,
    }
    with (run_dir() / "results.jsonl").open("a") as fh:
        fh.write(json.dumps(row) + "\n")
    print(f"[{status.upper():7}] {check_id}: {note}", flush=True)


# ---------------------------------------------------------------------------
# UI interaction
# ---------------------------------------------------------------------------

def uia_xml() -> str:
    result = adb("exec-out uiautomator dump /dev/tty", check=False, timeout=30)
    text = result.stdout
    match = re.search(r"<hierarchy.*?</hierarchy>", text, re.S)
    if not match:
        return "<hierarchy/>"
    return match.group(0)


def ui_nodes(text: str | None = None) -> list[dict]:
    root = ET.fromstring(text or uia_xml())
    nodes = []
    for node in root.iter("node"):
        bounds = node.attrib.get("bounds", "")
        nums = [int(n) for n in re.findall(r"-?\d+", bounds)]
        if len(nums) != 4:
            continue
        nodes.append({
            "text": node.attrib.get("text", ""),
            "desc": node.attrib.get("content-desc", ""),
            "class": node.attrib.get("class", ""),
            "enabled": node.attrib.get("enabled") == "true",
            "checkable": node.attrib.get("checkable") == "true",
            "checked": node.attrib.get("checked") == "true",
            "clickable": node.attrib.get("clickable") == "true",
            "bounds": nums,
        })
    return nodes


def find(text: str, *, exact: bool = False, clickable_only: bool = False,
         timeout: float = 0) -> dict | None:
    deadline = time.time() + timeout
    while True:
        for node in ui_nodes():
            hay = (node["text"], node["desc"])
            for value in hay:
                if not value:
                    continue
                hit = value.strip() == text if exact else text.lower() in value.lower()
                if hit and (not clickable_only or node["clickable"]):
                    return node
        if time.time() >= deadline:
            return None
        time.sleep(0.4)


def require(text: str, **kwargs) -> dict:
    node = find(text, **kwargs)
    if node is None:
        raise LookupError(f"UI text not found: {text!r}")
    return node


def center(node: dict) -> tuple[int, int]:
    x1, y1, x2, y2 = node["bounds"]
    return (x1 + x2) // 2, (y1 + y2) // 2


def tap_text(text: str, *, exact: bool = False, timeout: float = 10,
             clickable_only: bool = False) -> None:
    node = require(text, exact=exact, timeout=timeout,
                   clickable_only=clickable_only)
    x, y = center(node)
    adb(f"input tap {x} {y}")


def tap_bounds(x: int, y: int) -> None:
    adb(f"input tap {x} {y}")


def long_press_text(text: str, *, timeout: float = 10) -> None:
    x, y = center(require(text, timeout=timeout))
    adb(f"input swipe {x} {y} {x} {y} 900")


def swipe(x1: int, y1: int, x2: int, y2: int, duration: int = 400) -> None:
    adb(f"input swipe {x1} {y1} {x2} {y2} {duration}")


def swipe_dir(direction: str, *, start: float = 0.8, end: float = 0.2) -> None:
    size = window_size()
    w, h = size
    if direction == "up":
        swipe(w // 2, int(h * start), w // 2, int(h * end))
    elif direction == "down":
        swipe(w // 2, int(h * end), w // 2, int(h * start))
    elif direction == "left":
        swipe(int(w * start), h // 2, int(w * end), h // 2)
    elif direction == "right":
        swipe(int(w * end), h // 2, int(w * start), h // 2)
    else:
        raise ValueError(direction)


def type_text(text: str) -> None:
    adb(f"input text {shlex.quote(text)}")


def key(code: str) -> None:
    adb(f"input keyevent {code}")


def back() -> None:
    adb("input keyevent KEYCODE_BACK")


def dismiss_keyboard() -> None:
    adb("input keyevent KEYCODE_ESCAPE", check=False)


def screenshot(name: str) -> Path:
    path = run_dir() / "evidence" / "raw" / f"{name}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    result = adb("exec-out screencap -p", binary=True, check=False)
    data = result.stdout
    if not data.startswith(b"\x89PNG"):
        # Some adb versions append CRLF to binary output.
        data = data.replace(b"\r\n", b"\n")
    path.write_bytes(data)
    return path


def window_size() -> tuple[int, int]:
    out = adb("shell wm size").stdout
    match = re.search(r"(\d+)x(\d+)", out)
    if not match:
        raise RuntimeError(f"cannot parse window size: {out!r}")
    return int(match.group(1)), int(match.group(2))


def wait_for(text: str, timeout: float = 20, **kwargs) -> dict:
    node = find(text, timeout=timeout, **kwargs)
    if node is None:
        raise TimeoutError(f"text did not appear: {text!r}")
    return node


def wait_gone(text: str, timeout: float = 20) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        if find(text, timeout=0) is None:
            return
        time.sleep(0.4)
    raise TimeoutError(f"text did not disappear: {text!r}")


# ---------------------------------------------------------------------------
# App and device control
# ---------------------------------------------------------------------------

def install(apk: str) -> None:
    adb(f"install -r -g {shlex.quote(apk)}", timeout=300)


def clear() -> None:
    adb(f"shell pm clear {PKG}", check=False)


def launch(*, activity: str = "", extras: list[str] | None = None) -> str:
    extra = " ".join(extras or [])
    target = f"{PKG}/{activity}" if activity else PKG
    return adb(f"shell am start -W -n {target} {extra}").stdout


def force_stop() -> None:
    adb(f"shell am force-stop {PKG}")


def grant_all() -> None:
    perms = [
        "android.permission.READ_MEDIA_IMAGES",
        "android.permission.READ_MEDIA_VIDEO",
        "android.permission.READ_MEDIA_AUDIO",
        "android.permission.READ_MEDIA_DOCUMENTS",
        "android.permission.POST_NOTIFICATIONS",
    ]
    for perm in perms:
        adb(f"shell pm grant {PKG} {perm}", check=False)


def revoke(perm: str) -> None:
    adb(f"shell pm revoke {PKG} {perm}", check=False)


def screenshot_name(prefix: str) -> str:
    return f"{prefix}-{int(time.time() * 1000)}"


def screen_on() -> None:
    adb("shell input keyevent KEYCODE_WAKEUP", check=False)


def enable_semantics() -> None:
    """Make Flutter publish its semantics tree to uiautomator.

    Flutter only exposes widget labels to uiautomator while an accessibility
    service is active. TalkBack works for this. After the first enable it shows
    a notification-permission dialog; dismiss it with DPAD_DOWN + ENTER because
    TalkBack's touch exploration swallows a plain tap.
    """
    adb(
        "shell settings put secure enabled_accessibility_services "
        "com.google.android.marvin.talkback/"
        "com.google.android.marvin.talkback.TalkBackService"
    )
    adb("shell settings put secure accessibility_enabled 1")
    time.sleep(2)
    if find("notifications?", timeout=1):
        adb("shell input keyevent KEYCODE_DPAD_DOWN")
        adb("shell input keyevent KEYCODE_ENTER")
        time.sleep(2)
    adb("shell settings put secure touch_exploration_enabled 0", check=False)


def disable_semantics() -> None:
    adb("shell settings put secure accessibility_enabled 0", check=False)
    adb(
        "shell settings put secure enabled_accessibility_services null",
        check=False,
    )


def set_theme(dark: bool) -> None:
    adb(f"shell cmd uimode night {'yes' if dark else 'no'}")


def set_font_scale(scale: float) -> None:
    adb(f"shell settings put system font_scale {scale}")


def set_rotation(degrees: int) -> None:
    adb("shell settings put system accelerometer_rotation 0")
    adb(f"shell settings put system user_rotation {degrees // 90}")


def set_animations(enabled: bool) -> None:
    value = "1.0" if enabled else "0"
    for key in ("window_animation_scale", "transition_animation_scale",
                "animator_duration_scale"):
        adb(f"shell settings put global {key} {value}")


def set_airplane(enabled: bool) -> None:
    adb(f"shell svc wifi {'disable' if enabled else 'enable'}", check=False)
    adb(f"shell svc data {'disable' if enabled else 'enable'}", check=False)


def push_fixture(name: str, dest: str | None = None) -> str:
    src = FIXTURE_ROOT / name
    if not src.exists():
        raise FileNotFoundError(src)
    dest = dest or f"/sdcard/Download/burrow-qa/{name}"
    adb(f"shell mkdir -p {shlex.quote(str(Path(dest).parent))}")
    adb(f"push {shlex.quote(str(src))} {shlex.quote(dest)}")
    return dest


def pull_db(dest: str | None = None) -> Path:
    dest = Path(dest or run_dir() / "evidence" / "raw" / "app_db")
    dest.mkdir(parents=True, exist_ok=True)
    adb(f"exec-out run-as {PKG} tar -cf - databases > "
        f"{shlex.quote(str(dest / 'databases.tar'))}", check=False)
    return dest / "databases.tar"


def meminfo() -> str:
    return adb(f"shell dumpsys meminfo {PKG}").stdout


def gfxinfo() -> str:
    return adb(f"shell dumpsys gfxinfo {PKG} framestats").stdout


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def cmd_init(args: argparse.Namespace) -> None:
    run = init_run()
    manifest({
        "device": args.device,
        "apk": args.apk,
        "apk_sha256": sha256(args.apk) if args.apk else None,
        "harness": "qa/drive.py",
        "started": datetime.now(timezone.utc).isoformat(),
    })
    print(run)


def cmd_check(args: argparse.Namespace) -> None:
    global _device
    _device = args.device
    check(args.id, args.status, args.note_flag or args.note,
          args.evidence)


def cmd_shell(args: argparse.Namespace) -> None:
    print(adb(f"shell {args.command}").stdout, end="")


def cmd_ui(args: argparse.Namespace) -> None:
    for node in ui_nodes():
        if args.text and args.text.lower() not in (
            node["text"] + " " + node["desc"]
        ).lower():
            continue
        print(json.dumps(node, ensure_ascii=False))


def cmd_find(args: argparse.Namespace) -> None:
    node = require(args.text, timeout=args.timeout,
                   clickable_only=args.clickable_only)
    x, y = center(node)
    print(f"{x} {y}")
    if args.tap:
        adb(f"input tap {x} {y}")


def cmd_tap(args: argparse.Namespace) -> None:
    tap_text(args.text, exact=args.exact, timeout=args.timeout)


def cmd_swipe(args: argparse.Namespace) -> None:
    swipe_dir(args.direction)


def cmd_shot(args: argparse.Namespace) -> None:
    print(screenshot(args.name))


def cmd_wait(args: argparse.Namespace) -> None:
    wait_for(args.text, timeout=args.timeout)
    print("ok")


def cmd_semantics(args: argparse.Namespace) -> None:
    if args.state == "on":
        enable_semantics()
    else:
        disable_semantics()
    print("ok")


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("-d", "--device", default=os.environ.get("QA_DEVICE"))
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("init")
    s.add_argument("--apk")
    s.set_defaults(func=cmd_init)

    s = sub.add_parser("check")
    s.add_argument("id")
    s.add_argument("status", choices=["pass", "fail", "blocked", "skip"])
    s.add_argument("note", nargs="?", default="")
    s.add_argument("--note", dest="note_flag", default=None)
    s.add_argument("--evidence", nargs="*", default=[])
    s.set_defaults(func=cmd_check)

    s = sub.add_parser("shell")
    s.add_argument("command")
    s.set_defaults(func=cmd_shell)

    s = sub.add_parser("ui")
    s.add_argument("--text")
    s.set_defaults(func=cmd_ui)

    s = sub.add_parser("find")
    s.add_argument("text")
    s.add_argument("--timeout", type=float, default=15)
    s.add_argument("--clickable-only", action="store_true")
    s.add_argument("--tap", action="store_true")
    s.set_defaults(func=cmd_find)

    s = sub.add_parser("tap")
    s.add_argument("text")
    s.add_argument("--exact", action="store_true")
    s.add_argument("--timeout", type=float, default=10)
    s.set_defaults(func=cmd_tap)

    s = sub.add_parser("swipe")
    s.add_argument("direction",
                   choices=["up", "down", "left", "right"])
    s.set_defaults(func=cmd_swipe)

    s = sub.add_parser("shot")
    s.add_argument("name")
    s.set_defaults(func=cmd_shot)

    s = sub.add_parser("wait")
    s.add_argument("text")
    s.add_argument("--timeout", type=float, default=20)
    s.set_defaults(func=cmd_wait)

    s = sub.add_parser("semantics")
    s.add_argument("state", choices=["on", "off"])
    s.set_defaults(func=cmd_semantics)
    return p


def main() -> None:
    args = build_parser().parse_args()
    _device = args.device
    args.func(args)


if __name__ == "__main__":
    main()
