# Burrow release-gate QA harness

Adb-driven harness and fixture generator for the Android release gate. The
full plan is at `/home/paul/.opencode/plan/burrow-release-gate-qa-plan.md`.
Artifacts are written outside the repo to
`~/.cache/burrow-qa/runs/<UTC timestamp>/`.

## Requirements

- `adb` with one device or emulator connected.
- Python 3.10 or newer, standard library only.
- A built APK: `flutter build apk --release --target-platform android-x64`.
- Fixtures: `python3 qa/fixtures/build_fixtures.py`.

## Start a run

```bash
python3 qa/drive.py init --apk build/app/outputs/flutter-apk/app-release.apk
python3 qa/drive.py -d emulator-5554 install   # use adb install if absent
```

`init` stores the run folder in `~/.cache/burrow-qa/current_run`, so later
`check` calls append to the same `results.jsonl`.

## Semantics

Flutter only publishes widget labels to `uiautomator` while an accessibility
service is active. Enable TalkBack first:

```bash
python3 qa/drive.py -d emulator-5554 semantics on
```

The helper enables `com.google.android.marvin.talkback`, dismisses the
notification-permission dialog with DPAD navigation, and turns touch
exploration off so plain `input tap` still activates controls. Without this
step `uiautomator dump` sees only an empty Flutter view.

Widget labels arrive as `content-desc`, not `text`. `find`, `tap` and `ui`
match both.

## Common commands

```bash
python3 qa/drive.py -d emulator-5554 ui --text Tuck      # nodes matching text
python3 qa/drive.py -d emulator-5554 tap "Tuck in"       # tap by label
python3 qa/drive.py -d emulator-5554 shot p1-start       # PNG into the run
python3 qa/drive.py -d emulator-5554 wait "your burrow" --timeout 30
python3 qa/drive.py -d emulator-5554 swipe up
python3 qa/drive.py -d emulator-5554 shell "wm size"
python3 qa/drive.py check P1-01 pass "splash renders" --evidence path.png
```

Statuses are `pass`, `fail`, `blocked` and `skip`. Every check row records the
device, timestamp and copied evidence files.

## Fixtures

`qa/fixtures/build_fixtures.py` writes 36 files to
`~/.cache/burrow-qa/fixtures`: EPUB (valid, images, embedded font, 40
chapters, CJK, RTL, accents, no metadata, malformed, encrypted, empty chapter,
bad links, long word, emoji), PDF (text, outline, mixed page sizes, 500 pages,
damaged, encrypted), TXT (long, Windows-1252, BOM, empty), CBZ (200 pages
padded, unpadded, mixed sizes, RTL hint, corrupt page), CBR, and hostile
filenames.

CBR is written by `qa/fixtures/rar_store.py`, a minimal stored-entry RAR 4.x
writer, because no `rar` tool is installed and `7z` here cannot create RAR
archives. The output validates with `7z t`.

Push them with:

```bash
adb push ~/.cache/burrow-qa/fixtures/. /sdcard/Download/burrow-qa/
```

## Known harness limits

- `adb shell input text` sometimes drops or mangles characters while the UI is
  still animating. Clear the field and retype, and check the field contents in
  a screenshot before trusting a search result.
- `uiautomator dump` can take longer than 30 seconds while the app imports or
  scans. Wrap it in `timeout` and retry.
- System Settings screens (all-files access) expose few clickable nodes. Use
  the row coordinates from a screenshot and confirm with
  `adb shell appops get <pkg> MANAGE_EXTERNAL_STORAGE`.
- Emulators on this host segfaulted repeatedly with both host and software GL
  under import and scan load. Treat device failures as environment findings,
  not app findings, unless the app process is the one that died.

## Results so far

See `report.md` in the latest run folder for the generated summary.
