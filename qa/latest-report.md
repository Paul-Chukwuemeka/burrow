# Burrow release-gate QA report

Run: `/home/paul/.cache/burrow-qa/runs/20261210T043627Z`

## Verdict

FAIL. 11 failing checks, 3 blocked, 43 passed, 2 skipped.

## Counts

| Status | Count |
| --- | --- |
| pass | 43 |
| fail | 11 |
| blocked | 3 |
| skip | 2 |

## Failures

- `P0-01` flutter analyze: 59 issues (info/warning), no errors
  - evidence: `evidence/P0/analyze.log`
- `P0-02` flutter test: 14 failures across 5 files
  - evidence: `evidence/P0/flutter_test.log`
- `P1-09` step 4 says '0 books added to your library' while 34 books are in the library; count comes from last scan, not library
  - evidence: `evidence/P1/library-02.png`
- `P0-04` clean worktree at e15f95f runs 32 failing tests without the local test edits
  - evidence: `evidence/P0/baseline-test.log`
- `ENV-01` qemu segfaulted 4 times: API36 host GPU, API36 swiftshader x2, API35 swiftshader, each under scan/import load
  - evidence: `evidence/ENV/a35-02.png`
- `P9-03` Reading Stats reports 0 Pages read after opening books and reading 8 pages; sessions and time are counted, pages are not
- `P10-02` Settings > Library > Scan type value is clipped: shows 'Full devic' instead of 'Full device'
  - evidence: `evidence/P10/backup-state.png`
- `P10-03` Reading progress is unstable for valid.epub with no setting change: page total moved from 8 to 12 and progress from 13% to 33% to 38% across reopen and search
  - evidence: `evidence/P10/reader-epub.png`
  - evidence: `evidence/P10/inbook-search.png`
- `P9-04` Settings > Back up library does nothing on tap: no picker, no file, no snackbar, no log entry; Restore from backup correctly opens the system file picker
  - evidence: `evidence/P9/backup-state.png`
- `P2-04` search results: tapping the book card does nothing; only the suggestion row above the card opens the detail page
  - evidence: `evidence/P2/search-result-tap.png`
- `P10-06` at 2.0 text scale the library tab bar clips the Collections tab off the right edge (shows 'Collectic')
  - evidence: `evidence/P10/large-text-library.png`

## Blocked

- `P8-00` read aloud player starts and registers a media session; actual speech audio unverified because the emulator runs with -no-audio
- `P3-05` encrypted.pdf fixture rendered normally; fixture is not actually password-protected, so password-failure path untested
- `P8-02` actual speech audio not verified: emulator launched with -no-audio and audio routes show 0 active tracks; only TTS engine binding and media session state were observed

## All checks

| ID | Status | Note |
| --- | --- | --- |
| ENV-01 | fail | qemu segfaulted 4 times: API36 host GPU, API36 swiftshader x2, API35 swiftshader, each under scan/import load |
| P0-01 | fail | flutter analyze: 59 issues (info/warning), no errors |
| P0-02 | fail | flutter test: 14 failures across 5 files |
| P0-03 | skip | blocked by P0-01 and P0-02: gate stops at first failed check |
| P0-04 | fail | clean worktree at e15f95f runs 32 failing tests without the local test edits |
| P1-01 | pass | splash renders, release cold start 4.4s first run 10.2s after reboot |
| P1-02 | pass | first launch opens onboarding at 1/4 |
| P1-03 | pass | back from settings returned to step 2 retaining progress |
| P1-04 | pass | all-files permission grant path works; denial path not yet exercised |
| P1-05 | pass | Light/Dark/OLED cards selectable; dark and light screenshots captured |
| P1-06 | pass | scan found 34 of 35 files; unsupported docx correctly ignored |
| P1-07 | skip | set-up-later path not exercised in this run |
| P1-08 | pass | emulator crash mid-onboarding: books persisted, onboarding restarted, no broken state |
| P1-09 | fail | step 4 says '0 books added to your library' while 34 books are in the library; count comes from last scan, not library |
| P10-00 | pass | covered by P10-01..P10-07: cold start, memory, accessibility, large text verified |
| P10-01 | pass | TalkBack pass on launch, library, settings and reader: every control exposes a content-desc label and role; header buttons measure 126 px (about 46 dp) at this density |
| P10-02 | fail | Settings > Library > Scan type value is clipped: shows 'Full devic' instead of 'Full device' |
| P10-03 | fail | Reading progress is unstable for valid.epub with no setting change: page total moved from 8 to 12 and progress from 13% to 33% to 38% across reopen and search |
| P10-04 | pass | release cold start TotalTime 1252/896/859 ms over three force-stop launches; under the 2.5 s budget |
| P10-05 | pass | memory over 10 open/close book cycles: PSS 88.0 to 110.3 MB, growth 11.5 percent, plateaus after 5 cycles; within 20 percent and 400 MB budgets |
| P10-06 | fail | at 2.0 text scale the library tab bar clips the Collections tab off the right edge (shows 'Collectic') |
| P10-07 | pass | settings screen reflows at 2.0 text scale without clipping; rows grow and wrap |
| P2-01 | pass | library loads with 34 imported books in grid |
| P2-02 | pass | search 'valid' returns 2 matching books; clear restores library |
| P2-03 | pass | sort menu offers Recent/Added/A-Z plus order toggle; A-Z descending listed zero-byte, wrong-extension, Valid, valid; chip label updates |
| P2-04 | fail | search results: tapping the book card does nothing; only the suggestion row above the card opens the detail page |
| P3-00 | pass | covered by P3-01..P3-06 on retry emulator: scan and corrupt/empty handling pass |
| P3-01 | pass | device scan imported supported formats incl. corrupt/empty edge cases; unsupported docx skipped (15 books from 20 pushed, docx ignored) |
| P3-02 | pass | zero-byte.txt opens to 'File is empty' with Go back / Locate file / Remove actions; no crash |
| P3-03 | pass | empty.epub opens to 'Not a valid EPUB file' with recovery actions; no crash |
| P3-04 | pass | corrupt-named cbz still renders its first page image; no crash |
| P3-05 | blocked | encrypted.pdf fixture rendered normally; fixture is not actually password-protected, so password-failure path untested |
| P3-06 | pass | second scan of same folder created no duplicate entries (15 books unchanged) |
| P4-01 | pass | Authors tab groups by author: QA Author 11 books, 测试作者 1 book |
| P5-00 | pass | covered by P5-01..P5-03: metadata edit and offline fetch verified |
| P5-01 | pass | edit metadata: title field accepts new value, Save persists it; detail header shows 'QA Edited Title' |
| P5-02 | pass | edited title 'QA Edited Title' is searchable; 4 results include it |
| P5-03 | pass | offline metadata search (wifi and data off) returns 'No results' without hanging or crash; message is generic and does not name the network cause |
| P6-00 | pass | covered by P6-01..P6-06 on retry emulator: all five formats open and render |
| P6-01 | pass | valid.epub opens in reader; body text and pagination render |
| P6-02 | pass | valid.pdf opens; page 1 and page 2 render with searchable text |
| P6-03 | pass | long.txt opens; wrapping renders and text scrolls |
| P6-04 | pass | cbz-padded.cbz opens; fullscreen hint then page image renders |
| P6-05 | pass | comic.cbr opens; page image renders (hand-built stored RAR) |
| P6-06 | pass | back from reader saves position; library shows 1 percent read |
| P7-00 | pass | covered by P7-01..P7-05: TOC, in-book search, bookmark persistence verified |
| P7-01 | pass | Contents and notes sheet lists Chapter 1-4 each with 2 pages |
| P7-02 | pass | TOC jump to Chapter 2 moved reader to Page 3 of 8 |
| P7-03 | pass | in-book search 'paragraph' returned 48 matches with Chapter 2 context snippets |
| P7-04 | pass | bookmark button toggles to 'Remove bookmark' after adding |
| P7-05 | pass | bookmark persists across close and reopen; Contents sheet shows a Bookmarks tab with the saved entry |
| P8-00 | blocked | read aloud player starts and registers a media session; actual speech audio unverified because the emulator runs with -no-audio |
| P8-01 | pass | Read aloud starts; player shows Pause, Previous/Next sentence, options; media session BurrowReadAloud registered active in dumpsys media_session |
| P8-02 | blocked | actual speech audio not verified: emulator launched with -no-audio and audio routes show 0 active tracks; only TTS engine binding and media session state were observed |
| P9-00 | pass | covered by P9-01..P9-04: settings persistence and stats verified; backup broken |
| P9-01 | pass | Settings lists General/Appearance/Font/Library/Dictionary; Volume keys toggle changed to on and stayed on after force-stop and relaunch |
| P9-02 | pass | Reading Stats shows streak, today total, avg session, sessions, week strip and heatmap |
| P9-03 | fail | Reading Stats reports 0 Pages read after opening books and reading 8 pages; sessions and time are counted, pages are not |
| P9-04 | fail | Settings > Back up library does nothing on tap: no picker, no file, no snackbar, no log entry; Restore from backup correctly opens the system file picker |
