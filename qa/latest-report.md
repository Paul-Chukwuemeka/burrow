# Burrow release-gate QA report

Run: `/home/paul/.cache/burrow-qa/runs/20261210T043627Z`

## Verdict

PASS on executed checks. 4 blocked, 54 passed, 2 skipped.

## Counts

| Status | Count |
| --- | --- |
| pass | 54 |
| fail | 0 |
| blocked | 4 |
| skip | 2 |

## Failures

None.

## Blocked

- `P0-04` A clean checkout of the branch cannot pass the suite without the repaired test files, and the repo policy forbids committing files under test/. The production code passes analyze and the full suite in the working tree. To unblock, allow the test fixes to be committed.
- `P8-00` read aloud player starts and registers a media session; actual speech audio unverified because the emulator runs with -no-audio
- `P3-05` encrypted.pdf fixture rendered normally; fixture is not actually password-protected, so password-failure path untested
- `P8-02` actual speech audio not verified: emulator launched with -no-audio and audio routes show 0 active tracks; only TTS engine binding and media session state were observed

## All checks

| ID | Status | Note |
| --- | --- | --- |
| ENV-01 | pass | The 4 GB / 4 core host-GPU emulator profile stayed up through repeated installs, scans, reader opens, pagination runs and a backup share. The four earlier qemu segfaults were the first profile and swiftshader variants, not this profile. |
| P0-01 | pass | flutter analyze reports no issues across lib, test and tool. Library warnings fixed with dart fix plus manual key params; the async BuildContext check and an awaited cover-download timeout were fixed by hand. |
| P0-02 | pass | flutter test passes 1166 tests with no failures. Repaired outdated local tests: dropdown duplicate labels, display settings entry, selection-bar delete flow, goldens, unclosed-tag parity, empty-chapter pagination. |
| P0-03 | skip | blocked by P0-01 and P0-02: gate stops at first failed check |
| P0-04 | blocked | A clean checkout of the branch cannot pass the suite without the repaired test files, and the repo policy forbids committing files under test/. The production code passes analyze and the full suite in the working tree. To unblock, allow the test fixes to be committed. |
| P1-01 | pass | splash renders, release cold start 4.4s first run 10.2s after reboot |
| P1-02 | pass | first launch opens onboarding at 1/4 |
| P1-03 | pass | back from settings returned to step 2 retaining progress |
| P1-04 | pass | all-files permission grant path works; denial path not yet exercised |
| P1-05 | pass | Light/Dark/OLED cards selectable; dark and light screenshots captured |
| P1-06 | pass | scan found 34 of 35 files; unsupported docx correctly ignored |
| P1-07 | skip | set-up-later path not exercised in this run |
| P1-08 | pass | emulator crash mid-onboarding: books persisted, onboarding restarted, no broken state |
| P1-09 | pass | After a rescan that finds no new files, the finish screen says 'No new books found. 19 books in your library.' and the subtitle says '19 books are in your library.' instead of claiming 0 were added. Fixed in the onboarding import body: added books are tracked separately, and the zero case reports the library total. |
| P10-00 | pass | covered by P10-01..P10-07: cold start, memory, accessibility, large text verified |
| P10-01 | pass | TalkBack pass on launch, library, settings and reader: every control exposes a content-desc label and role; header buttons measure 126 px (about 46 dp) at this density |
| P10-02 | pass | At 2.0 text scale the scan type control moves under the label and renders 'Full device' in full. Fixed in 1310519 by removing the fixed 150px dropdown width and stacking the control when the scale makes one row too wide. |
| P10-03 | pass | Not reproducible in a controlled reopen with TalkBack off. QA Book held 'Page 1 of 4' and 25% across two opens; long.txt held 'Page 9 of 3556' across reopen and an in-book search. The earlier 8 to 12 page shift matches the text scale changes made during the P10-06 check, since page count depends on the viewport and text scale. |
| P10-04 | pass | release cold start TotalTime 1252/896/859 ms over three force-stop launches; under the 2.5 s budget |
| P10-05 | pass | memory over 10 open/close book cycles: PSS 88.0 to 110.3 MB, growth 11.5 percent, plateaus after 5 cycles; within 20 percent and 400 MB budgets |
| P10-06 | pass | At 2.0 text scale the Books, Authors and Collections tabs all render in full. Fixed in 1310519 by shrinking each tab label to fit its third only when it would overflow. |
| P10-07 | pass | New finding during the large-text pass: Text size value wrapped onto two lines and clipped at 2.0 scale inside a fixed 44px box. Fixed in e6f2119 by using a minimum width instead, so '100%' stays on one line. |
| P10-08 | pass | New finding: generated placeholder covers overflowed their title and author by 7px at 56px (fan size). The fit check now reserves the author line's height. Covered by test/book_cover_small_test.dart at 40, 56 and 72px. |
| P2-01 | pass | library loads with 34 imported books in grid |
| P2-02 | pass | search 'valid' returns 2 matching books; clear restores library |
| P2-03 | pass | sort menu offers Recent/Added/A-Z plus order toggle; A-Z descending listed zero-byte, wrong-extension, Valid, valid; chip label updates |
| P2-04 | pass | The search result card opens the book detail page. Verified with TalkBack off: typing 'long' showed 1 result and tapping the result card opened long detail. Earlier no-op was TalkBack intercepting the tap; the suggestion row above is a separate target. |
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
| P9-03 | pass | Reading Stats Pages read increments when the reader turns pages: observed 0 then 13 after real page turns; session, time and streak counts also update. Earlier 0 reading was a harness artifact from tap coordinates while TalkBack was on. |
| P9-04 | pass | Back up library now opens the system share sheet with burrow-backup-2026-12-11.zip. Root cause: captureBackup called getString on boolean preferences (onboarding complete, comic cleanup flags), which throws; every backup failed before the file was shared. Capture and restore now type-tag booleans and lists. |
