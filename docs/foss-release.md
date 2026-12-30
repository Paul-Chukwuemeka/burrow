# FOSS Release Guide

Burrow is released under `GPL-3.0-or-later`. The root `LICENSE` file contains the full license text, and `rust/Cargo.toml` declares the same SPDX identifier.

## GitHub Releases

1. Update the version in `pubspec.yaml` (`version: X.Y.Z+N`).
2. Add a release note at `fastlane/metadata/android/en-US/changelogs/N.txt` for F-Droid and the GitHub Release description.
3. Commit the changes and tag the release with the matching version:

   ```sh
   git tag -a vX.Y.Z -m "Burrow X.Y.Z"
   git push origin vX.Y.Z
   ```

The `release` workflow runs Rust and Dart checks first, then checks that the tag matches `pubspec.yaml` and the changelog is present. It builds and verifies signed split-per-ABI APKs, creates a source tarball, copies the release notes, writes `SHA256SUMS`, and publishes all files on the GitHub Release page. The four Android signing secrets documented in the README must be present. You can also trigger the workflow manually from **Actions → release → Run workflow** to publish the current `pubspec.yaml` version under a run-numbered tag.

## F-Droid

F-Droid listing text, screenshots, icon, and the changelog live under `fastlane/metadata/android/en-US/` and are read automatically from the latest release tag.

The build recipe for the main F-Droid repository is prepared at `docs/fdroid/com.paulchukwuemeka.burrow.yml`. To submit it:

1. Push the release commit and create the matching `vX.Y.Z` tag.
2. Replace `REPLACE_WITH_V1_0_0_COMMIT_SHA` in the recipe with the full commit hash (`git rev-parse vX.Y.Z`).
3. Fork `https://gitlab.com/fdroid/fdroiddata`, add the recipe as `metadata/com.paulchukwuemeka.burrow.yml`, and open a merge request. Add `New App` or the appropriate update label.
4. Validate locally if `fdroidserver` is available:

   ```sh
   fdroid rewritemeta com.paulchukwuemeka.burrow
   fdroid lint com.paulchukwuemeka.burrow
   ```

The recipe installs Rust and `cargo-ndk` during the build, uses the Flutter version in `.flutter-version`, and builds one APK per ABI with the Gradle property `burrowAllowUnsignedRelease=true`. F-Droid signs its own builds, so its APK signing key differs from the GitHub Releases key. Users cannot update between the two channels without uninstalling; mention this in release notes when both channels are active. Reproducible builds can align the keys later.

The current F-Droid recipe is a ready-to-submit draft and may need small adjustments by F-Droid maintainers for their current buildserver image.

## Third-party notices

- `vendor/lexicor` is a vendored fork of Lexicor under the MIT license (`vendor/lexicor/LICENSE`).
- Bundled fonts (Fraunces, Literata, Bitter, PT Serif, Atkinson Hyperlegible, Source Sans 3, Inter, and Public Sans) are distributed under the SIL Open Font License 1.1. Their upstream projects are linked from Google Fonts.
- The optional offline dictionary data is downloaded at runtime from the project's GitHub Releases and derives from Wiktionary data prepared by kaikki.org (CC BY-SA 4.0 and GFDL). It is not bundled in the APK.
- Optional metadata and cover lookups contact Google Books and Open Library only when the user starts a search.
- Rust dependency licenses are audited in CI with `cargo-deny` using `rust/deny.toml`.
