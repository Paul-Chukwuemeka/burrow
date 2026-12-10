# Burrow release-gate QA report

Run: `/home/paul/.cache/burrow-qa/runs/20261210T043627Z`

## Verdict

FAIL. 5 failing checks, 9 blocked, 10 passed, 2 skipped.

## Counts

| Status | Count |
| --- | --- |
| pass | 10 |
| fail | 5 |
| blocked | 9 |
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

## Blocked

- `P2-03` sort menu offers Recent/Added/A-Z with order toggle and label updates; list order not verified before emulator crash
- `P6-00` opening EPUB/PDF/CBZ/CBR/TXT not reached: emulator segfaulted three times under load
- `P3-00` import/scan corner cases not reached: emulator segfaulted mid-run; duplicate rescan (0 new, 0 added) did pass
- `P5-00` metadata edit and online fetch not reached: emulator unstable
- `P7-00` TOC/search/bookmarks/highlights not reached: emulator unstable
- `P8-00` read aloud not reached: emulator unstable and no audio output verification on this host
- `P9-00` settings/backup/statistics not reached: emulator unstable
- `P10-00` performance and accessibility pass not reached: emulator unstable
- `P6-01` valid.epub not opened: API35 emulator segfaulted as library opened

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
| P10-00 | blocked | performance and accessibility pass not reached: emulator unstable |
| P2-01 | pass | library loads with 34 imported books in grid |
| P2-02 | pass | search 'valid' returns 2 matching books; clear restores library |
| P2-03 | blocked | sort menu offers Recent/Added/A-Z with order toggle and label updates; list order not verified before emulator crash |
| P3-00 | blocked | import/scan corner cases not reached: emulator segfaulted mid-run; duplicate rescan (0 new, 0 added) did pass |
| P4-01 | pass | Authors tab groups by author: QA Author 11 books, 测试作者 1 book |
| P5-00 | blocked | metadata edit and online fetch not reached: emulator unstable |
| P6-00 | blocked | opening EPUB/PDF/CBZ/CBR/TXT not reached: emulator segfaulted three times under load |
| P6-01 | blocked | valid.epub not opened: API35 emulator segfaulted as library opened |
| P7-00 | blocked | TOC/search/bookmarks/highlights not reached: emulator unstable |
| P8-00 | blocked | read aloud not reached: emulator unstable and no audio output verification on this host |
| P9-00 | blocked | settings/backup/statistics not reached: emulator unstable |
