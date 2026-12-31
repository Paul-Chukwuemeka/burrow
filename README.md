<p align="center">
  <img src="assets/newsplash.png" alt="Burrow logo" width="180"/>
</p>

<p align="center">
  <strong>A minimal, fast, local-first e-book reader for Android</strong><br>
  Built with Flutter, a native Rust engine, and Material 3 Expressive
</p>

<p align="center">
  <a href="https://github.com/Paul-Chukwuemeka/burrow/releases/latest">
    <img src="https://img.shields.io/github/v/release/Paul-Chukwuemeka/burrow?logo=github&style=for-the-badge&label=Latest%20Release" alt="Latest release">
  </a>
  <a href="https://github.com/Paul-Chukwuemeka/burrow/releases">
    <img src="https://img.shields.io/github/downloads/Paul-Chukwuemeka/burrow/total?logo=github&style=for-the-badge" alt="Total downloads">
  </a>
  <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android 7.0+">
  <img src="https://img.shields.io/badge/License-GPLv3-blue?style=for-the-badge" alt="GPLv3 license">
  <img src="https://img.shields.io/badge/Engine-Rust-000000?style=for-the-badge&logo=rust&logoColor=white" alt="Rust engine">
</p>

<p align="center">
  <img src="docs/screenshots/library.png" alt="Burrow library screen" width="200"/>
  <img src="docs/screenshots/reader.png" alt="Burrow reader screen" width="200"/>
  <img src="docs/screenshots/appearance.png" alt="Burrow reader appearance settings" width="200"/>
  <img src="docs/screenshots/stats.png" alt="Burrow reading stats screen" width="200"/>
</p>

## What It Is

Burrow is an offline-first Android reader for EPUB, PDF, TXT, CBZ, and CBR books. It keeps your library index, covers, reading positions, highlights, notes, collections, and stats on the device. No account, no subscription, and no ads.

All parsing and metadata extraction run in one native Rust engine. Optional network features run only when you ask for them.

Android application ID: `com.paulchukwuemeka.burrow`

## Features

| Area | Highlights |
| --- | --- |
| Formats | EPUB reflow, PDF native rendering, TXT pagination, and CBZ/CBR comics with zoom, vertical scrolling, fit-to-width default, landscape spreads, and series navigation |
| Library | Grid and list views, sort, filters, search, multi-select, collections, built-in Reading/Finished/New groups, archive, and trash |
| Import | Two-phase import shows books at once, then fills title, author, cover, and description in the background; folder scan with duplicate skipping, missing-file repair, and bounded CBR cover extraction with deferred cover backfill |
| Reading | Light, sepia, dark, and OLED themes; brightness; bundled fonts including Atkinson Hyperlegible; font size, line height, justification, margins, EPUB style respect, keep screen on, in-place rotation, and optional landscape spreads for PDFs and comics |
| Highlights and notes | Select text to highlight or annotate; quotes/notes tab, bookmarks, table of contents, jump back to a highlight, and export as Markdown or JSON |
| Read aloud | Android system TTS in a foreground service with sentence highlight, play/pause, sentence skip, sleep timer, speech rate, pitch, voice choice, and screen-off playback |
| Dictionary | Offline Wiktionary lookup with a one-time ~50 MB download, external dictionary app routing, and native Android Define support |
| Stats | Day streak, reading time, pages read, sessions, longest session, books started and finished, weekly heatmap, and per-book stats |
| Backup and restore | Local index-only `.zip` backup and previewed merge restore, covering covers, highlights, notes, collections, and stats; books relink after a folder scan |
| Metadata | On-demand metadata and cover fetch from Google Books and Open Library, plus manual editing |
| Interface | Material 3 Expressive, adaptive compact/medium/expanded layouts, tablet and foldable layouts, press-morph buttons and controls, spring chip motion, and reduced-motion support |

## Release notes

### Recent additions

- Reader layout: rotate in place, use optional two-page landscape spreads for PDFs and comics, and switch comics to vertical scrolling with fit-to-width as the default.
- Comics: extract CBR covers during scan, bound large cover reads, and backfill deferred covers when a comic opens.
- Controls: buttons, chips, FABs, settings rows, and selection controls morph on press and stay morphed while active or selected.
- Reader chrome: keep controls on one line with horizontal scrolling, add edge fades, and cycle reader rotation from one button.
- Highlights, notes, and quotes live in each book, jump back to the passage, and export as Markdown or JSON.
- Backup and restore: export a local `.zip`, preview the merge, and relink book files with a folder scan.
- Read aloud: listen with Android system TTS, follow the sentence highlight, set a sleep timer, and keep playing with the screen off.
- Library tools: archive, trash, multi-select actions, duplicate skipping, and missing-file repair.
- Onboarding: a redesigned first-run flow for folder scanning and theme choice.

## Offline and network use

Burrow works offline by default. Network features start only from a user action.

| Feature | Service | When it runs |
| --- | --- | --- |
| Offline dictionary | Wiktionary data prepared from kaikki.org and hosted as a Burrow release asset | On first dictionary use; one download of about 50 MB, then verified and cached locally |
| Metadata and cover fetch | Google Books and Open Library | Only when you open Fetch metadata (auto-fetches the book, then manual search) |
| Everything else | None | Local only; no account, ads, or tracking |

## Tech Stack

| Area | Technology |
| --- | --- |
| Language | Dart, Rust, Kotlin |
| UI | Flutter, Material 3 Expressive |
| State | Flutter controllers built on `ChangeNotifier` |
| Content engine | Rust via `flutter_rust_bridge`, with `html5ever`, `quick-xml`, `cssparser`, `selectors`, `zip`, and `rars` |
| Database | Drift (SQLite) |
| Preferences | `shared_preferences` |
| PDF | `pdfrx` |
| System integration | Android TTS, `file_picker`, `archive`, `permission_handler`, `share_plus`, `screen_brightness`, `wakelock_plus` |
| Build and CI | Gradle with `cargo-ndk`, GitHub Actions, fastlane metadata |

## Download

Use [Burrow releases](https://github.com/Paul-Chukwuemeka/burrow/releases). Pick `burrow-<tag>-arm64-v8a.apk` for most devices, `burrow-<tag>-armeabi-v7a.apk` for older 32-bit devices, or `burrow-<tag>-x86_64.apk` for x86_64 emulators. Each release also includes a source tarball, release notes, and `SHA256SUMS`.

GitHub release APKs are signed with Burrow's release key. F-Droid builds use F-Droid's own key, so moving between the two channels requires an uninstall that clears app data. Back up the library before switching. The F-Droid recipe is prepared at [docs/fdroid/com.paulchukwuemeka.burrow.yml](docs/fdroid/com.paulchukwuemeka.burrow.yml) and is not yet submitted.

## Build From Source

Clone the repository:

```sh
git clone https://github.com/Paul-Chukwuemeka/burrow.git
cd burrow
```

Fetch dependencies and run on a connected device or emulator:

```sh
flutter pub get
flutter run
```

Build a release APK split by ABI (recommended):

```sh
flutter build apk --release --split-per-abi
```

The main output is `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`. Gradle builds the Rust engine for `armeabi-v7a`, `arm64-v8a`, and `x86_64` with `cargo-ndk` as part of the Android build.

Install on a device:

```sh
adb install build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Useful checks:

```sh
flutter analyze
flutter test
cargo test --manifest-path rust/Cargo.toml
cargo build --manifest-path rust/Cargo.toml --release
flutter test tool/cbr_scan_cover_checks.dart
```

## Signing

Release APKs are signed with Burrow's own key, not the debug key. The key lives **outside the repo** at `~/.config/burrow/signing/burrow-release.jks`, and `android/key.properties` (gitignored) points at it:

```properties
storeFile=/home/paul/.config/burrow/signing/burrow-release.jks
storePassword=…
keyAlias=burrow
keyPassword=…
```

- **Back both up.** If the keystore or its password is lost, no future build can update an installed Burrow. Android only accepts updates signed with the same key, so recovery means uninstalling and losing the reader's library.
- **No debug-key fallback.** Without `key.properties`, a release build fails with an error rather than producing a debug-signed APK. A debug-signed build shares the `applicationId` but not the signature, so it could never update a signed install. Debug builds and `flutter run` are unaffected.
- **Unsigned source builds.** F-Droid and other source-build environments can pass `-PburrowAllowUnsignedRelease=true` (or set `ORG_GRADLE_PROJECT_burrowAllowUnsignedRelease=true`) to build an unsigned release APK for external signing.

## Continuous integration and releases

The `android-build` GitHub Actions workflow builds split-per-ABI APKs on every push to `main`, on pull requests, and on manual runs. Each run uploads its APKs as workflow artifacts.

Pushing a `v*` tag starts the `release` workflow. It runs Rust and Dart checks, validates that the tag matches `pubspec.yaml` and that the version changelog exists, builds and verifies signed release APKs, and publishes them with a source tarball, release notes, and `SHA256SUMS` on the GitHub Release page. You can also run the workflow manually with **Run workflow**, which builds the current `pubspec.yaml` version without needing a tag. See [docs/foss-release.md](docs/foss-release.md) for the release steps and the prepared F-Droid metadata and build recipe.

To build signed release APKs in CI, add these repository secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | The release keystore encoded with `base64 -w 0 ~/.config/burrow/signing/burrow-release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | The keystore password |
| `ANDROID_KEY_ALIAS` | `burrow` |
| `ANDROID_KEY_PASSWORD` | The key password |

When all four secrets are present, the workflow writes a temporary `android/key.properties`, runs `flutter build apk --release --split-per-abi`, and removes the signing files afterward. When they are absent, the workflow builds debug APKs so pushes still produce an installable artifact.

## Content engine

All parsing and metadata extraction run in a single **Rust engine** (native, via `flutter_rust_bridge`; see `rust/`). It handles every supported format: EPUB, TXT, CBZ, CBR (via the `rars` crate), and a PDF metadata stub.

There is no Dart parser, no engine flag, and no fallback. `LibraryService.epubEngine` always resolves to the Rust engine, and a failed `RustLib.init()` surfaces FFI errors to the caller (placeholder UI, retryable metadata) instead of switching engines.

## Platform support

The native `.so` is currently built for Android only through the Gradle `cargo-ndk` task. iOS has no Rust `.so` packaged, so reading hard-fails on iOS until a cargokit/FFI packaging step lands. See [ROADMAP.md](ROADMAP.md) for planned work and deliberate non-goals.

## Project structure

```text
lib/
  screens/      library, reader, settings, onboarding, stats, archive
  services/     import, backup, read-aloud, dictionary, Rust bridge
  widgets/      cards, reader chrome, sheets, controls
  theme/        Material 3 tokens, type, shape, and motion
rust/           EPUB, TXT, and comic engine plus metadata extraction
android/        Android shell, Rust NDK build, release signing guard
fastlane/       F-Droid/Play listing text, changelogs, and screenshots
docs/           design notes, verification, F-Droid recipe, and screenshots
```

## License

Burrow is free software licensed under the GNU General Public License v3.0 or later (`GPL-3.0-or-later`). See [LICENSE](LICENSE). The vendored `vendor/lexicor` package keeps its own MIT license. Bundled fonts are distributed under the SIL Open Font License 1.1. See [docs/foss-release.md](docs/foss-release.md) for third-party notices and F-Droid submission notes.
