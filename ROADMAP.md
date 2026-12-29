# Burrow — Roadmap

Status: active
Derived from: [`docs/feature-gap-map.md`](docs/feature-gap-map.md) (2026-11-09) and the [device feature map](docs/readera-cdisplayex-device-feature-map.md) (2026-12-17)
Scope: Android first; iOS is explicitly out of scope until the Rust engine can
be packaged for it.
Implementation sequence and validation: [long-term plan](docs/long-term-plan.md).

## How to read this

This roadmap is organized in **phases, not dates**. A phase ships when its items
meet their "done when" tests, not when a calendar says so.

- **Now** — the next release. Closing the gaps that make readers keep another
  app installed.
- **Next** — the release after. Depth, polish, and reach.
- **Later** — bets worth keeping on the list, not commitments.
- **Not doing** — features that would fight the product's identity.

Each item lists why it matters, the smallest useful shape, and what "done"
means. Items graduate to a design doc in `docs/superpowers/specs/` before
implementation begins.

## Product guardrails

Burrow is a **minimal, fast, local-first e-book reader**. Every item is judged
against three questions:

1. Does it help someone finish a book they are already reading?
2. Can it work offline, with no account?
3. Does it stay out of the way when unused?

If an item fails all three, it belongs in **Not doing**.

---

## Current implementation order (2026-12-17)

The [device feature map](docs/readera-cdisplayex-device-feature-map.md) updates
older status claims below. Work in focused, designed increments:

1. [Allow landscape in all readers](docs/reader-landscape-design.md) and preserve position on resize; add a
   rotation control, then PDF and comic landscape spreads. Reflowable
   two-column layout is a separate follow-up.
2. Add Translate and Web Search selection actions using Android intents.
3. Add reader-only custom fonts, then typography controls. Design continuous
   reflowable scroll separately, including locator and annotation mapping.
4. Add per-book fixed-layout crop and night inversion; evaluate borders and
   edge-matched backgrounds with real documents.
5. Continue MOBI/AZW3, then assess FB2 and additional comic archives.
6. Add a searchable annotations hub, reviews and quick Favorites/To Read
   smart groups, followed by automatic local backup with restore preview.

Remote sources, cloud sync, kids mode and a learner dictionary remain later
bets. Automatic backup scope and the exact rotation control need design; do not
assume that index-only backups include book files.

## Now — close the daily-reading gaps

**Theme:** no daily reading task should force the user into another app.

### 1. Highlights, quotes, and notes — shipped

**Why:** the single biggest functional gap. Burrow can select text, but cannot
keep it. Every surveyed competitor can.

**Smallest useful shape:**
- New `Highlights` table: `bookId`, chapter, flat start/end offsets, selected
  text, colour, optional note, `createdAt`.
- Selection toolbar gains **Highlight** and **Note**.
- A Quotes/Notes tab beside TOC and Bookmarks in the reader.
- Tap a highlight to jump back to it; edit or delete from the list.
- Export as Markdown and JSON.

**Done when:** a highlight survives app restart, appears in the book's quote
list, jumps back to the right passage in EPUB, PDF, and TXT, and exports.

**Depends on:** nothing. Start here.

### 2. Local backup and restore — shipped

**Why:** Burrow persists the library index, progress, bookmarks, collections,
and stats in SQLite and has no export of any kind. A lost phone loses all of it.
Cloud sync is not required to fix the data-loss problem.

**Decision:** local only for now. Cloud sync is not in scope and is not a
prerequisite for this item.

**Smallest useful shape:**
- Export a single archive: database contents as JSON, plus covers and cached
  metadata.
- Import through the file picker with a merge/preview step.
- No account, no network, no background upload.

**Done when:** a clean install can restore a library from the export and reopen
books at their saved positions.

**Depends on:** nothing.

### 3. Read aloud (TTS) — shipped

**Why:** expected by mainstream readers and an accessibility win. Four of the
six surveyed competitors have it.

**Decision:** a core feature, not an optional add-on.

**Smallest useful shape:**
- Android system TTS, no cloud voice.
- Play/pause, speed, pitch, and voice selection in the reader chrome.
- Sentence-level highlight that follows the spoken text.
- Stops cleanly on chapter end or app background.

**Done when:** a user can listen to an EPUB chapter with the screen off and
resume where playback stopped.

### 4. Translate selection

**Why:** the dictionary handles words, not sentences, and "share" is the current
workaround.

**Smallest useful shape:**
- **Translate** action in the selection toolbar.
- Route to installed translator apps through the existing share/intent layer.
- No bundled translation model and no mandatory API key.

**Done when:** selecting a sentence and tapping Translate opens a translator
with the sentence pre-filled.

**Depends on:** nothing. Reuses `SharePlus`/intent plumbing.

### 5. Format expansion: MOBI and AZW3

**Why:** Kindle libraries are common, and every surveyed competitor covers at
least one of these. FB2 and other formats stay in Later until there is demand.

**Smallest useful shape:**
- Add both formats to `BookFormat`, the import filters, the Android intent
  filters, and the Rust parser path.
- Extract title, author, cover, and TOC through the existing metadata pipeline.
- Fail loudly on DRM-protected files instead of importing garbage text.

**Done when:** a MOBI and an AZW3 file import, show metadata and a cover, and
read with pagination and TOC.

**Depends on:** parser work in `rust/`; design doc required.

### 6. Custom fonts and continuous scroll

**Why:** two comfort features competitors treat as standard. Burrow ships nine
bundled fonts and paginated reflow only.

**Smallest useful shape:**
- Import `.ttf`/`.otf` through the file picker, store in app support, register
  with `FontLoader`, list alongside bundled fonts.
- Add a scrolling mode for reflowable chapters, reusing the existing
  position/progress machinery.
- Keep pagination as the default.

**Done when:** an imported font survives restart and a user can read an EPUB in
continuous scroll without losing their place when switching modes.

**Depends on:** reader layout work; design doc required.

### Quick wins to land alongside

These are small, visible, and unblock trust in the roadmap:

- Ship rule-based smart groups (see Next); the README bullet now matches the
  current built-in groups, so this is an upgrade rather than a correction.
- ~~Add an **Export library** entry as soon as item 2 exists.~~ Done: Settings →
  Data → *Back up library* / *Restore from backup*.
- Add the onboarding completion page and Settings re-entry from
  `design/onboarding-redesign.md`.
- Bring the README up to date with archive, trash, multi-select, dictionary
  chooser, metadata fetch, missing-file recovery, and comic zoom.

### Shipped in this phase

- **Highlights, quotes, and notes** — `44156b1..0398811` (unreleased).
  Selection toolbar gains Highlight and Note; Quotes/Notes tab beside TOC and
  Bookmarks; EPUB/PDF/TXT locators; Markdown and JSON export; tap a highlight in
  the reader to act on it. Design and plan live in `docs/superpowers/`
  (untracked, per project policy).
- **Local backup and restore** — `6f135f6..2dda728` (unreleased).
  Index-only `.zip` export (manifest + covers), previewed transactional merge,
  archived books included. Books come back as Missing and are
  reattached by a folder scan: `missing_matcher.dart` now falls back to a
  filename match when a copied file's mtime changed.

  **Deviation from the item's done-when:** the backup does not carry book files,
  so "reopen books at their saved positions" holds only after the user
  re-imports or rescans their books. This was a deliberate scope decision.
  On-device restore verification (export → reinstall → restore → rescan → reopen)
  has **not** been performed yet; automated round-trip tests cover the data.
- **Read aloud (TTS)** — `6ab5fe8..a0b8a4b` (unreleased).
  Android system TTS in a foreground service: media-session notification with
  pause/resume and sentence skips, playback continues with the screen off,
  audio focus pauses on transient loss. Reader chrome with play/pause, skip,
  sleep timer, and sentence highlight; speed/pitch/voice in settings (speed and
  pitch apply live); "Read from here"/"Read selection"; a checkpoint persists
  book/chapter/offset until the book ends. Excluded from PDFs and comics.
  Two review rounds; verified on an emulator: screen-off playback and
  checkpoint resume both pass the item's done-when.

---

## Next — depth, polish, and reach

### 7. Rule-based smart groups

**Why:** the code has three fixed buckets (Reading, Finished, New). The README
now describes those honestly, so this is an upgrade rather than a correction.

**Smallest useful shape:** saved filters over the existing filter fields
(status, format, genre, series, progress), with a name and an optional icon.

**Done when:** a user can create "Unread sci-fi under 300 pages" and see it
persist across restarts.

### 8. Onboarding redesign completion

**Why:** `design/onboarding-redesign.md` describes a flow that is mostly
unbuilt. The current 4-page flow works; the redesign adds personality and
recovery.

**Remaining scope:** typography step, completion page with a summary, Settings
re-entry, sample/free books for empty devices, post-scan cover carousel, and the
analytics events that have no UI to fire from yet.

### 9. Duplicate review

**Status:** content fingerprints already skip duplicates during import.

**Remaining scope:** surface skipped or potential duplicates and let the user
review or merge them when needed.

### 10. Full-text library search

**Why:** library search currently covers title and author. Large libraries need
content search, which the in-book search engine already makes possible.

**Smallest useful shape:** index chapter text during import; search across the
library with per-book result counts.

### 11. Reading goals and stats export

**Why:** stats are already a differentiator. Goals and export turn them into a
habit and make the data portable.

**Smallest useful shape:** daily/weekly time or page goals, streak continuity,
and CSV/JSON export of the existing session data.

### 12. Reader polish

**Why:** the last comfort gap between Burrow and mature readers.

**Scope:** hyphenation, dual-page/landscape for reflowable text, and optional
page-turn effects. Keep smooth scroll from item 6 as the base.

---

## Later — bets, not commitments

| Item | Why it might matter | Why it waits |
|---|---|---|
| OPDS / Calibre / Calibre-Web | strong fit for self-hosted libraries | niche; adds a network surface |
| FB2 support | common in some markets | Kindle formats are the agreed first step |
| Localization (non-English) | English-only limits reach | English-only is intentional for now |
| iOS packaging | README flags iOS as hard-broken | needs Rust FFI packaging and a maintainer |
| Home-screen widget / quick actions | convenience | no daily-reading impact |
| App-wide lock | privacy | no lock exists now; the hidden-archive PIN was removed and a fresh design would be needed |
| Cloud progress sync | multi-device continuity | only after local backup is solid and proven |
| Audiobook support | adjacent market | different product surface |

---

## Not doing

These are deliberate anti-goals, not backlog items:

- **Built-in bookstore, DRM/LCP, or audiobook store.** Requires accounts,
  payments, and rights management; fights local-first.
- **Social features, public profiles, or reading feeds.** Not a reading task.
- **AI chat, "read this for me", or generated summaries.** Adds cost and
  dependency without helping someone finish their book.
- **Feature-parity for its own sake.** The target is the daily reading loop, not
  a checklist.
- **Office/HTML/CHM/DJVU document viewing.** Useful to some, but these are
  document-viewer features rather than e-book-reader table stakes.

---

## Decisions made

These were settled on 2026-11-09 and now shape the phases above.

| Decision | Answer | Effect |
|---|---|---|
| Cloud sync vs local export | **Local only for now** | item 2 exports an archive; cloud sync stays in Later |
| TTS: core or add-on | **Core** | item 3 stays in Now with full playback controls |
| Which format first | **Kindle** | item 5 covers MOBI and AZW3; FB2 moves to Later |
| Is "minimal" a hard constraint | **Yes** | Not-doing list holds; OPDS and widgets stay Later |
| Language support | **English only for now** | localization moves from Next to Later |

---

## How this stays current

- The gap map is the evidence; this file is the order of work.
- When an item gets a design doc, link it here under the item.
- When an item ships, move it to a **Shipped** line at the bottom of its phase
  with the release and commit range.
- If reality changes (a competitor ships something new, a user need surfaces),
  update `docs/feature-gap-map.md` first, then re-order here.
