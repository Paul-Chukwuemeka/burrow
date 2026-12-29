# ReadEra and CDisplayEx device feature map

Date: 2026-12-17
Device: Samsung SM-G973F (Galaxy S10), Android 12 (API 31), 1080x2280 workspace.
Burrow checked at: `main` working tree, commit `f8b9a0c` plus current uncommitted work.

## How this was checked

- **ReadEra** (`org.readera`) version **26.12.04+2380**.
- **CDisplayEx** (`com.progdigy.cdisplay`) version **1.3.96**, Full edition.
- Both apps were opened on the device and walked through their library, reader,
  reader menus, selection menus, and settings screens.
- Their APK resource strings and manifests were inspected to catch features that
  were not opened in the UI. Items marked with `*` come from APK resources or
  manifest and were not all exercised on screen.
- Burrow was checked against the current code in `lib/`, `rust/`, and existing
  design notes. The older `docs/feature-gap-map.md` (2026-11-09) is now stale for
  several shipped features: highlights and notes, local backup and restore,
  read aloud, content duplicate skipping, comic series navigation, and auto-scan
  on open.

## Top findings

Burrow already matches or beats both apps on annotations, offline dictionary,
backup safety, missing-file recovery, reading statistics, and comics performance.
The biggest gaps that can send a reader back to ReadEra or CDisplayEx are:

1. **Burrow forces portrait in the reader.** Both competitors support landscape
   or rotation control, and ReadEra offers two-page landscape reading.
2. **No custom font import and thin typography controls.** ReadEra allows user
   fonts, hyphenation, paragraph spacing, paragraph indent, text alignment
   choices, vertical writing, and two-page landscape.
3. **No translate or web search from a text selection.** ReadEra puts Copy,
   Quote, Translate, Dictionary, Note, Web Search, Share, and menu customization
   in the selection flow.
4. **Fixed-layout viewers lack page cleanup and image controls.** CDisplayEx has
   crop borders, page border, automatic background color, gamma, white balance,
   vibrance, 32-bit color, and export current page. ReadEra has night-mode PDF
   image inversion and smart crop/split controls.
5. **Format breadth is much smaller.** ReadEra reads EPUB, PDF, TXT, FB2, MOBI,
   DOC, DOCX, RTF, CHM, DJVU, Markdown, CBZ, and CBR. CDisplayEx adds CB7, CBT,
   TAR, 7Z, and image folders. Burrow reads EPUB, PDF, TXT, CBZ, and CBR only.
6. **No global annotations or reviews hub.** ReadEra collects quotes, notes,
   bookmarks, and reviews across books, authors, and collections, with search.
   Burrow keeps highlights per book and hides the review text inside metadata
   editing.
7. **No Favorites or To Read shelves.** Both competitors have quick reading-list
   flags. Burrow has collections and derived reading progress, but no direct
   favorite or want-to-read marker.
8. **No auto backup and no remote library path.** ReadEra has scheduled local
   backups and Google Drive sync (Premium). CDisplayEx reads from Komga, Kavita,
   Samba, FTP/FTPS, Google Drive, OneDrive, Dropbox, and Mega.

## Feature matrix

Legend: `✓` supported, `◐` partial or limited, `-` not found, `n/k` not
confirmed. `*` marks APK-resource evidence.

### Formats, import, and files

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| EPUB / PDF / TXT | ✓ | ✓ | ✓ PDF; EPUB/TXT not its focus |
| CBZ / CBR | ✓ | ✓ | ✓ |
| MOBI / FB2 / DJVU | - | ✓ MOBI, FB2, DJVU | - |
| DOC / DOCX / RTF / CHM / Markdown | - | ✓ | - |
| CB7 / CBT / TAR / 7Z / image folders | - | -/`n/k` | ✓* |
| Android open, send, and file association intents | ✓ | ✓ | ✓ |
| Device and folder scan | ✓ device + single folder | ✓ all scopes, custom scopes, Downloads, TXT rules | ✓ monitored folders and locations |
| Auto-scan on open or autostart | ✓ auto-scan on first open per session | ✓ autostart scan, scanning background tasks | ✓ file monitoring and locations |
| Exclude folders or books from scan | - | ✓ | ◐ hidden folders only |
| Duplicate handling | ✓ content fingerprint skip on import | ◐ scan-time duplicate search* | n/k |
| Archive and restore from trash | ✓ archive keeps file readable; trash | ◐ Trash with card-only or file delete | - |
| Missing-file recovery and relink | ✓ unique | ◐ "document not found" state only* | - |
| Password-protected books | - (clear error only) | ✓ password prompt* | - |
| File manager actions in app | - | ✓ rename, move, copy, create folder, delete file | - |

### Library and organization

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| Grid and list view | ✓ | ✓ Brief, Full, Grid, Thumbnails, Mobile view* | ✓ grid and list |
| Sort fields | ✓ recent, added, title | ✓ name, time, file name, file size, modified, date read, added, type, author, series, position, ascending/descending | ✓ name, oldest/newest, access date, size, ascending/descending, do not sort |
| Filters and browse sections | ✓ format, status, genre, series; authors, collections | ✓ Reading Now, Books, Favorites, To Read, Have Read, Authors, Series, Collections, Formats, Folders, Downloads, Trash | ✓ Reading, Series, Folders, Read, Unread, Favorites, Downloads, Read Lists* |
| Favorites / To Read / Have Read flags | - (collections only) | ✓ all three | ✓ Favorites, Want To Read, Read/Unread* |
| Manual mark read or unread | ✓ mark finished; reset progress | ✓ Have Read, To Read, progress states | ✓ mark read, mark unread |
| Collections or reading lists | ✓ collections with ordering | ✓ collections | ✓ collections and read lists* |
| Comic series and issue navigation | ✓ inferred series, virtual folders, previous/next issue | ◐ series browsing only | ✓ Series view, open next book |
| Folder or location browsing | - | ✓ Folders, Downloads, file-system root* | ✓ Folders and Locations |
| Metadata edit and fetch | ✓ full metadata form, Google Books and Open Library fetch | ✓ edit metadata, bulk edit all books by author or series | ◐ file-name based* |
| Reviews and ratings | ◐ review text field only, hidden in Edit metadata | ✓ 1 to 5 rating plus review, Reviews grouping* | - |
| Search library | ✓ title or author only | ✓ books, authors, series, quotes and notes, voice input* | ✓ library and current folder |
| Reading statistics | ✓ time, pages, sessions, streak, heatmap, per book | - | ◐ cumulative folder statistics |
| Duplicate review or merge UI | - (silent skip) | n/k | n/k |

### Text reading and typography

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| Theme count | ✓ 5 reader themes plus brightness | ✓ Day, Night, Night contrast, Sepia, Sepia contrast, Twilight, Console* | ◐ global Night Mode |
| Bundled fonts | ✓ 9 reader fonts plus UI fonts | ✓ built-in fonts | n/a for comics |
| Custom font import | - | ✓ Premium and `/sdcard/fonts` folder* | - |
| Font size, line height, margin | ✓ | ✓ | - |
| Font weight or thickness | - | ✓ | - |
| Paragraph spacing and indent | - | ✓ | - |
| Alignment | ✓ Left, Justify | ✓ Left, Right, Center, Justify, Original | - |
| Hyphenation | - | ✓ | - |
| Text direction and vertical writing | - (LTR only) | ✓ LTR, RTL, vertical writing* | - |
| Embedded EPUB styles and fonts | ◐ Respect EPUB styles toggle and embedded fonts | ✓ embedded fonts, overwrite styles* | - |
| Continuous scroll for reflowable text | - (PDF and comics have scroll modes) | ✓ vertical page flipping or scroll mode | n/a |
| Landscape and two-page reading | - (reader forces portrait) | ✓ orientation setting, two pages in landscape, single-column large screen* | ✓ rotation lock; vertical and RTL |
| Keep screen on and volume-key pages | ✓ | ✓ volume buttons, keep screen on + 10 min | ✓ volume control, keep screen on |
| Page indicators | ◐ page slider and page count | ✓ line, page number, percent, or hidden, horizontal and vertical indicators* | ✓ page slider and page count |
| Reader shortcuts and gestures | ◐ fixed tap zones, double tap zoom in PDF/comic | ✓ brightness swipe, day/night corner touch, bookmark corner tap, touch lock, flipping by touch* | ✓ configurable single tap, long press, slide, tap zones, volume control, navigation bar, double-tap scroll, animation timings* |
| In-book search | ✓ EPUB, PDF, TXT | ✓ in-document text search, voice input* | ◐ search current folder only |
| Bookmarks | ✓ | ✓ plus quick corner-tap bookmark and global bookmarks* | - |
| TTS / read aloud | ✓ EPUB/TXT only; system and neural voices, background service, speed, pitch, sleep timer, sentence highlight, read selection and read from here | ✓ all supported docs including PDF/DJVU; background, voices, per-language voices, multilingual mode, timer, footnotes, skip headers/footers* | - |
| Resume position | ✓ | ✓ read book when start, resume | ✓ resume reading, open at last page |

### Selection, annotations, and lookup

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| Selection toolbar | ✓ Define, Copy, Share, Read from here, Read selection, Highlight, Note | ✓ Copy, Quote, Translate, Dictionary, Note, Web Search, Share, Customize* | - text selection is not the focus |
| Translate selection | - | ✓ choose translator app, long press to switch* | - |
| Web search selection | - | ✓ choose browser and search engine* | - |
| External dictionary chooser | ✓ | ✓ | - |
| Built-in offline dictionary | ✓ Wiktionary download plus native DEFINE app | ✓ personal dictionary, not a general offline dictionary* | - |
| Personal word list or learner dictionary | - | ✓ foreign, personages, and subject dictionaries, word forms, highlights words in all books, review section* | - |
| Highlights and quotes | ✓ colors, notes, tap actions, Markdown and JSON export | ✓ quotes, note, quote colors (Premium), global sections* | - |
| Global quotes, notes, and reviews screen | - | ✓ grouped by book, author, collection; search quotes and notes* | - |
| Export annotations | ✓ Markdown and JSON | ◐ share backup; no plain annotation export found* | - |
| Page or image sharing | - (selection share only) | ✓ quote share strings* | ✓ export current page |

### Comics and fixed-layout

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| Paginated, vertical, LTR, RTL comic reading | ✓ | ◐ zoom and CBR/CBZ support; mode details not checked | ✓ paginated, vertical, RTL, reverse controls |
| Fit modes and zoom/pan | ✓ contain, width, height; zoom and pan | ✓ PDF, DJVU, comics zoom | ✓ zoom in/out, fit controls |
| Lazy load and large archive performance | ✓ lazy page provider, decode-ahead | n/k | ✓ cache size in megapixels, thumbnails, streaming |
| Series navigation and previous/next issue | ✓ | ◐ series grouping only | ✓ open next book, series view |
| Comic page preview strip | ✓ | ◐ page thumbnails (Premium)* | ◐ page slider only |
| Crop borders or margins | - | ✓ smart crop and split settings* | ✓ crop borders |
| Page border | - | - | ✓ |
| Automatic background color | - | - | ✓ |
| Color corrections | - | - | ✓ gamma, white balance, vibrance, true color 32-bit* |
| Night image inversion for PDF | - | ✓ invert images for night PDF reading* | ◐ Night Mode |
| Lock or auto rotation | - (forced portrait) | ✓ screen orientation* | ✓ lock rotation, auto rotation |
| Export current page | - | ◐ share image* | ✓ |

### Backup, sync, account, and platform

| Capability | Burrow | ReadEra | CDisplayEx |
|---|---|---|---|
| Manual local backup and restore | ✓ index, covers, prefs; preview and merge | ✓ manual backup; backups exclude book files | n/k |
| Automatic backup | - | ✓ auto backup setting | n/k |
| Cloud sync | - | ✓ Google Drive sync (Premium), progress, files with all/partial/manual and Wi-Fi-only options* | ◐ synchronise read status setting* |
| Remote libraries and streaming | - | - | ✓* Komga, Kavita, Samba, FTP, FTPS, Dropbox, Google Drive, OneDrive, Mega; allow streaming |
| Kids mode and parental control | - | ✓ passcode, kids collections, content filter* | - |
| Accounts | none | optional email, Google, Huawei for sync and Premium* | cloud logins for remote sources |
| UI localization | English only | ✓ 50+ interface languages* | ✓ automatic UI language and selector* |
| Open multiple documents in separate windows | - | ✓ multi-document mode via Android Active Apps* | - |

## Already matched or ahead: protect these

- **Local-first ownership and library recovery:** archive, trash, missing-file
  badges, relink, metadata edit, content duplicate skip, and restore preview.
- **Annotations and export:** highlights with colors, notes, tap actions, and
  Markdown/JSON export. ReadEra has a better global view, but Burrow has better
  explicit export.
- **Read aloud for EPUB and TXT:** background foreground service, media session,
  screen-off playback, system and downloadable neural voices, speed, pitch,
  sleep timer, checkpoint resume, read selection and read from here. This is
  stronger than ReadEra on EPUB/TXT and has no paywall.
- **Offline dictionary integration:** Wiktionary download, external dictionary
  chooser, native define app. ReadEra adds a personal word list, but Burrow is
  stronger for one-tap offline lookup.
- **Reading statistics:** time, pages, sessions, streak, heatmap, per-book stats.
  Neither competitor shows comparable reading-time statistics.
- **Comic performance:** lazy archive provider, decode-ahead, zoom and pan,
  vertical and RTL modes, page preview strip, series inference, and previous or
  next issue. CDisplayEx competes on controls and sources, not Burrow's core
  reader.
- **Library hygiene:** two-phase import, background metadata, cover fetch,
  metadata edit, archive and trash, missing-file reconciliation, duplicate
  content skip, and auto-scan on open.
- **PDF engine:** outline, search, continuous scroll, horizontal LTR/RTL,
  zoom/pan, text selection, highlights. CDisplayEx treats PDF as basic support
  and ReadEra's PDF advantages are mostly image cleanup and TTS.

## Candidate feature map

Ordering favors daily reading value, how many competitors have the feature, and
fit with "minimal, fast, local-first, offline, no account". Effort is a rough
relative size, not a commitment.

### P0 - close daily-reading gaps

| # | Feature | Seen in | Why it matters | Smallest useful shape |
|---|---|---|---|---|
| 1 | Landscape, rotation lock, and two-page reading | ReadEra, CDisplayEx | Burrow currently forces portrait in the reader. Tablets, foldables, and comic/PDF spreads are unusable horizontally. | Allow sensor rotation plus a rotation toggle in reader chrome. For PDF and comics, offer single page or two-page spread in landscape. For reflowable text, start with single column landscape, then two-page landscape. Preserve the exact position across rotation. |
| 2 | Fixed-layout page cleanup: auto crop, page border, auto background, night invert | ReadEra, CDisplayEx | Scanned comics and PDFs waste screen space on margins, show wrong background bars, and glare in the dark. | Auto-detect and trim uniform page borders with a per-book toggle. Add optional page border and background matched to page edge color. Add PDF/comic night inversion with an off switch. |
| 3 | Translate and web search from selection | ReadEra | Dictionary covers single words; sentences still need Share as a workaround. | Add Translate and Web Search to the selection toolbar using installed app intents and the existing picker pattern. Long press can change the default translator or search provider. No backend and no API key. |
| 4 | Custom font import and typography controls | ReadEra | Readers with favorite fonts, dyslexia-friendly fonts, or non-English scripts need their own fonts. Spacing and hyphenation change reading comfort. | Import TTF/OTF through picker, copy into app support, register with `FontLoader`, persist, and list beside bundled fonts. Follow with hyphenation, paragraph spacing, first-line indent, font weight, and more alignment choices. |
| 5 | Continuous vertical scroll for reflowable text | ReadEra | Paginated-only EPUB/TXT is a common reason to keep another reader. PDF and comics already have scroll modes in Burrow. | Add a scroll mode for reflowable chapters with position mapping back to paginated mode. Keep pagination as the default and reuse existing highlight, bookmark, and search locators. |
| 6 | Format breadth | ReadEra, CDisplayEx | Unsupported files cannot be read at all. Both competitors cover broader document or archive families. | Execute the agreed MOBI/AZW3 work first. Add FB2 next. For comics, add CB7, CBT, and image-folder import; they are smaller wins than Office formats. Keep DJVU and Office formats in Later unless users ask. |

### P1 - depth and polish

| # | Feature | Seen in | Why it matters | Smallest useful shape |
|---|---|---|---|---|
| 7 | Global quotes, notes, and reviews hub | ReadEra | Saved highlights are useful only inside each book today. Readers want to revisit passages and notes across the library. | Add an Annotations destination grouped by book, author, or collection with search and jump-to-passage. Surface the existing `Book.review` field in details and add an optional 1 to 5 rating. |
| 8 | Favorites and To Read shelves | ReadEra, CDisplayEx | Both competitors offer a one-tap want-to-read or favorite flag. Collections are heavier for a quick shelf. | Add `favorite` and `wantToRead` flags with quick book-card actions and built-in smart groups. Keep existing reading-progress statuses for Reading and Finished. |
| 9 | Automatic local backup | ReadEra | Burrow backup is manual. A lost phone loses data between manual exports. | Schedule a quiet local backup after library changes or on launch into rotating backup files. Keep restore preview. Decide whether book files are optional in the archive. |
| 10 | PDF read-aloud and TTS refinements | ReadEra | Burrow TTS excludes PDFs entirely. ReadEra can read PDF/DJVU and helps with footnotes, headers, and multiple languages. | Extract PDF text layer for TTS with skip headers/footers. Add footnote reading and automatic voice switching for mixed-language text if the engine supports it. |
| 11 | Comic and PDF color corrections plus decode cap | CDisplayEx | Scanned comics often need gamma, white balance, or vibrance fixes. Large archives need a quality and memory cap. | Add gamma, white balance, vibrance, and true-color toggles to the existing reader settings. Add a cache or decode megapixel cap beside the existing lazy provider. |
| 12 | Password prompt for encrypted files | ReadEra | Encrypted PDF, CBZ, and CBR files currently stop at an error. | Prompt for a password on password-required errors, retry in the Rust or PDF engine, and remember only for the session. |
| 13 | Share or export the current page | CDisplayEx | Readers share comic panels, PDF pages, or a page for notes. | Render the current page to an image and route through the existing share flow. |

### P2 - later bets and specialist features

| # | Feature | Seen in | Why it might matter | Smallest useful shape |
|---|---|---|---|---|
| 14 | Remote comic and book sources | CDisplayEx | Comic power users expect Komga, Kavita, Samba, or FTP without copying files. Existing roadmap has OPDS and Calibre in Later. | Start with optional local-network sources: Komga and Kavita, then SMB. Add cloud drives later. Keep remote libraries optional and clearly separate from local data. |
| 15 | Personal learner dictionary | ReadEra | Language learners can save words with translations, notes, word forms, and see them highlighted in every book. This is a strong differentiator for students. | Start with a personal word list with custom note or translation and highlight matches across the library. Add categories and review lists only if used. |
| 16 | Kids mode and parental control | ReadEra | Shared family devices benefit from content filtering and a passcode. | Passcode lock for a kids shelf, limited to selected collections and hidden entry points. Revisit existing "app lock is Later" decision first. |
| 17 | Folder browsing and scan exclusions | ReadEra, CDisplayEx | Users who organize files by folder need to browse by location or stop scanning noisy folders. | Add a derived Folders view from stored paths and an exclusion list for scan roots. No need for full file manager actions. |
| 18 | Power-user reader gestures and chrome | ReadEra, CDisplayEx | Both let readers tune taps, volume, brightness, and visible controls. Some quick wins fit accessibility and one-handed use. | Pick a small subset: brightness swipe, touch lock, configurable left/right tap zones, volume-key mapping, page indicator style. Avoid a dense settings clone. |
| 19 | Cloud progress sync | ReadEra, CDisplayEx | Multi-device progress and annotations are useful, but the project already decided local-only sync for now. | Only after local auto backup is solid. Prefer WebDAV or user-owned storage over vendor accounts if it is revisited. |

## Deliberately not prioritized

- **Built-in store, DRM, audiobook store, social feed, AI chat:** already listed
  as anti-goals in `ROADMAP.md`; no competitor check changes that.
- **Multi-document mode via Active Apps:** ReadEra only. Useful on some tablets,
  but not a daily reading blocker.
- **Full file manager inside the library:** ReadEra offers rename, move, copy,
  and new folder. Burrow metadata editing and missing-file recovery cover the
  common case without turning the app into a file manager.
- **Office, HTML, and CHM viewers:** ReadEra covers them, but the product
  decision already puts document-viewer formats behind e-book formats.
- **UI localization:** ReadEra ships many languages and CDisplayEx selects UI
  language automatically. Burrow made English-only an explicit decision for now;
  revisit if market expansion changes that.
- **Reader cache size and true-color settings:** CDisplayEx exposes these, but
  Burrow's lazy provider and decode-ahead already handle large comics well.
  Include only if memory reports demand it.

## Quick wins worth pulling forward

1. Expose `Book.review` on book details and add a 1 to 5 rating field.
2. Add a Favorites flag with one tap on book cards and in book details.
3. Add Translate and Web Search actions to the selection toolbar using intents.
4. Add landscape rotation unlock and two-page landscape for PDF and comics.
5. Add auto-crop margins and page-border toggle for PDF and comics.
6. Add automatic local backups using the existing backup archive format.
7. Surface per-book highlight counts and open the Quotes tab from book details.

## Decisions needed before implementation

- Should landscape support start with PDF and comics only, or include reflowable
  two-column landscape in the same project?
- Should custom fonts apply to reader only, the app UI too, or both?
- Do Favorites and To Read become built-in smart groups, or just reserved
  collections with quick actions?
- Should automatic backups remain index-only, or include book files with a size
  warning?
- Are learner dictionary and kids mode strategic bets, or should both stay out
  to protect the minimal identity?
- Is any remote source in scope before local auto backup is finished? If yes,
  prefer Komga/Kavita or SMB over cloud accounts.

## Evidence index

Device observations:

- ReadEra 26.12.04+2380 package `org.readera`; drawer sections, Settings,
  reading-settings overlay, reader menu, More menu, and selection More menu.
- ReadEra APK resources confirm supported formats, typography settings, scan
  scopes and exclusions, backup and sync, kids mode, personal dictionary,
  reviews and ratings, and TTS options.
- CDisplayEx 1.3.96 package `com.progdigy.cdisplay`; library side sheet,
  Settings pages, reader overlay, reader three-dot menu, selection-free comic
  view, and page slider.
- CDisplayEx APK resources and manifest confirm archive and image-folder types,
  network source names, color corrections, gestures, reading lists, and remote
  library options.

Burrow code and docs:

- `lib/models/book.dart`: `BookFormat` has five formats; review and annotation
  fields exist; `formatFromExtension` falls back to TXT.
- `lib/services/scan_service.dart`: default extensions are EPUB, TXT, PDF, CBZ,
  CBR.
- `lib/services/library_service.dart`: content duplicate skip, auto-scan,
  archive, missing-file relink, settings persistence.
- `lib/screens/reader_screen.dart`: forced portrait lock at lines 390 to 394;
  TTS hidden for PDF and comics at line 328; selection toolbar wiring; highlight
  actions; export.
- `lib/widgets/selection_toolbar.dart`: Define, Copy, Share, Read from here,
  Read selection, Highlight, Note.
- `lib/widgets/settings_sheet.dart`: reflowable, PDF, and comic settings panels.
- `lib/controllers/comic_controller.dart`: comic modes, fit, zoom, decode.
- `lib/services/backup_service.dart`: backup format, manifest, restore flow.
- `lib/widgets/read_aloud_card.dart` and `lib/services/read_aloud_platform.dart`:
  TTS controls and engine bridging.
- `ROADMAP.md`: shipped highlights, backup, TTS; pending formats, custom fonts,
  continuous scroll; deliberate non-goals.
- `docs/feature-gap-map.md`: older broader survey; update or link this report
  where its shipped status is stale.
