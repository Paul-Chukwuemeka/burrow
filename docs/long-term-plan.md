# Burrow long-term implementation plan

Date: 2026-12-17  
Status: active working plan  
Sources: [Roadmap](../ROADMAP.md), [device feature map](readera-cdisplayex-device-feature-map.md), and the [historical feature survey](feature-gap-map.md).

This plan turns the roadmap into a sequence of deliverable increments. The
phases express dependencies and priority, not calendar promises. The roadmap
remains the product-priority authority; this file records implementation scope,
validation, and decisions as work proceeds. Create and link a design before
implementing each substantial item, as required by the roadmap.

## Product constraints

Burrow remains minimal, fast, local-first, offline-capable, and account-free.
Preserve existing highlights and exports, reading positions, dictionary access,
read-aloud, statistics, backup and recovery, and comic performance. New reader
settings should stay unobtrusive and default to current behavior where possible.
Android is the target; iOS packaging is a separate later project.

## Current baseline

Highlights and notes, manual index backup and previewed restore, EPUB/TXT
read-aloud, fingerprint-based duplicate skipping, missing-file recovery, and
comic series navigation are already implemented. The backup does not contain
book files; restored files require relinking or scanning. The portrait-only
reader request has been removed in the current work, but device rotation and
position recovery have not yet been verified. The rotation control and spreads
are not yet implemented. The targeted Flutter run had three reader-chrome and
brightness failures whose baseline has not been established.

## Phase 1 — reliable landscape reading

**Goal:** make existing readers usable in landscape without losing the user's
place. See the [landscape design](reader-landscape-design.md).

1. Establish the baseline for the three failing reader tests and resolve any
   regressions introduced by this work. Verify that Android system rotation
   works when entering and leaving the reader.
2. Exercise position preservation across portrait/landscape changes for
   EPUB, TXT, PDF, CBZ and CBR. Cover resize during pagination, page turns,
   selection, zoom and app background/resume as applicable.
3. Design and implement a reader-scoped rotation control with system, portrait
   and landscape choices. Restore the app's previous orientation behavior on
   exit; persist a preference only if the design calls for it.
4. Add optional landscape spreads for PDF and comics. Define cover treatment,
   odd page counts, reading direction, page numbering, zoom and transitions
   back to single-page mode. Preserve the current page throughout.
5. Design reflowable two-column landscape separately; retain single-column
   landscape until its pagination and locator behavior is ready.

**Done when:** rotation and resizing retain a usable position in every reader,
the control does not affect other screens, and spread navigation works in LTR
and RTL. Automated viewport tests and physical Android checks both pass.

## Phase 2 — selection and typography

**Goal:** make selected passages useful outside Burrow and improve reading
comfort without a service dependency.

1. Add Translate and Web Search actions to the selection flow using Android
   intents and the existing chooser patterns. Define behavior when no suitable
   app is installed, and check text selection in EPUB, TXT and PDF. Avoid
   exposing selected text to a provider until the user chooses the action.
2. Design reader-only custom font import: validate TTF/OTF, copy files into app
   support storage, register fonts, persist metadata, handle missing or invalid
   files, and provide removal and fallback. Decide explicitly how font files
   interact with backup and restore.
3. Add typography controls incrementally: paragraph spacing and first-line
   indent, font weight and alignment choices, then hyphenation where the engine
   supports it. Respect embedded-style behavior and ensure settings changes
   preserve reading position.
4. Design and implement continuous scrolling for reflowable text. Map the same
   locators between scrolling and pagination; preserve bookmarks, highlights,
   search results, read-aloud positions and progress when switching modes.
   Keep pagination as the default.

**Done when:** selection actions open appropriate apps or provide a useful
fallback; imported fonts survive restart and fail safely; text settings and
scroll-mode changes preserve locations and annotations. Test representative
long books and scripts as well as accessibility text scaling.

## Phase 3 — fixed-layout comfort

**Goal:** improve scanned pages without sacrificing performance or fidelity.

1. Design per-book crop and inversion settings with reversible defaults. Detect
   uniform margins conservatively, including pages with artwork at the edge;
   allow the user to disable cropping.
2. Implement PDF and comic night inversion with a clear off switch. Verify
   images, text, selection overlays and highlights remain usable.
3. Evaluate optional page borders and edge-matched backgrounds with varied
   documents. Add them only if the result improves real reading cases.
4. Consider color correction, page export and cache/decode limits as separate
   follow-ups, guided by demand and memory measurements.

**Done when:** settings persist per book, original content is untouched, crop
and inversion can be disabled, and large documents remain responsive within the
existing comic memory and decode behavior. Test mixed page sizes and both
scroll and paginated modes.

## Phase 4 — format expansion

**Goal:** open more books while keeping import, metadata and reading behavior
consistent.

1. Complete the agreed MOBI/AZW3 design and parser work. Wire formats through
   scanning, intents, metadata, covers, navigation and the reader. Give a clear
   error for DRM or unsupported variants rather than importing corrupt text.
2. Assess FB2 next, including metadata, images, chapters and typography.
3. Assess CB7, CBT and image-folder import against archive support, safety,
   memory use and Android storage permissions. Ship each only with meaningful
   fixtures and performance checks.
4. Leave Office, HTML, CHM and DJVU outside the current product scope unless
   the roadmap is deliberately revisited.

**Done when:** representative supported files import, display metadata and
covers, navigate, reopen at the saved position and fail clearly for unsupported
cases. Test malformed files and archive limits as well as normal fixtures.

## Phase 5 — library depth and recovery

**Goal:** make saved reading material easier to revisit and protect.

1. Design a global annotations destination with search, grouping and
   jump-to-passage. Reuse existing locators and exports; account for missing
   or archived books and deleted annotations.
2. Surface the existing review field in book details; design an optional rating
   with migration, editing and backup/restore coverage.
3. Add Favorites and To Read as built-in smart groups with quick actions. Keep
   those flags distinct from actual reading progress. Define filtering,
   migrations and backup/restore before implementation.
4. Design automatic local backups using the existing archive and restore
   preview. Set a safe trigger, retention and failure behavior. Decide backup
   destination and whether book files are included; do not imply that local
   files on the same device protect against loss of the device. Preserve manual
   export and test restore after a clean install.
5. Revisit duplicate review and merge UI: content duplicates are already
   skipped, so focus on visibility and safe handling rather than reimplementing
   detection. Evaluate broader saved filters, including the roadmap's
   rule-based smart groups.

**Done when:** annotations and shelves survive migration and restore; jumping
opens the intended passage; backup retention and failures are visible enough to
be trustworthy; and clean-install restoration is verified with the documented
book-file recovery flow.

## Phase 6 — remaining roadmap depth

These items can be scheduled when the preceding dependencies or user evidence
justify them:

- Reduce startup time: measure cold and warm launch on the target Android
  device, identify work blocking the first interactive frame (engine/plugin
  setup, database open and migration, settings load, library and cover
  loading), and defer nonessential work until after first paint. Keep resume
  and saved-state behavior intact, and record before and after timings.
- Finish the onboarding redesign: typography, completion, Settings re-entry,
  sample books, post-scan presentation and the documented analytics decisions.
- Evaluate full-text library search with indexing cost, storage, privacy and
  removal/reindex behavior specified before implementation.
- Add reading goals and statistics export without weakening existing session
  tracking or portability.
- Consider PDF read-aloud from the text layer, including reading order and
  header/footer handling; leave mixed-language voice selection and footnotes
  for designs supported by actual engine capabilities.
- Evaluate reader gestures, folder browsing and scan exclusions based on user
  need. Keep settings small and accessible.

Each item needs its own design, acceptance criteria and verification before it
moves into an active release.

## Later decisions and exclusions

Remote sources (including OPDS, Calibre, Komga, Kavita and SMB), cloud progress
sync, a learner dictionary, kids mode, localization, iOS, widgets and audiobook
support remain later bets, not commitments. Revisit user demand, privacy and
maintenance cost before starting. Cloud sync follows a proven local backup
story. English-only and local-only sync remain the current decisions. Store,
DRM, social feed and AI chat remain roadmap anti-goals.

## Release and tracking practice

- Break each phase into reviewable changes with a linked design and explicit
  acceptance criteria; update status here and in the roadmap as work ships.
- Add tests for migrations, persistence, locators, backup and restore where the
  change affects them; run relevant reader and import regression suites.
- Run physical-device checks for orientation, Android intents, storage and
  reader performance. Record device, OS and results rather than assuming a
  widget test proves platform behavior.
- Record unresolved failures, limitations and user-facing migrations with each
  release. Preserve existing uncommitted work while developing.
