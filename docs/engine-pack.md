# On-demand native engine pack

The two large speech libraries are not in the APK. They are downloaded as one
ZIP per ABI on first launch, verified by SHA-256, extracted to app storage, and
loaded from there.

The pack contains:

- `libsherpa-onnx-jni.so`, the Piper fallback engine
- `libonnxruntime.so`, the Paradee engine runtime

The Rust content engine (`librust_lib_burrow.so`) and the small
`libonnxruntime4j_jni.so` wrapper stay in the APK. Reading must not depend on
the download: if the pack is missing or the server is offline, EPUB, TXT,
comic and PDF opens still work, and only neural read-aloud falls back to the
system voice.

## Serving

`EnginePackManager.DEFAULT_BASE_URL` points at `http://192.168.1.20:8000/`.
That server serves the release directory. The app asks for
`engine-packs.txt` first, then for the ZIP named in that manifest. Android
clear-text traffic is limited to `192.168.1.20` and `10.0.2.2` in
`res/xml/network_security_config.xml`. Point the constant at an HTTPS host for
a real deployment and tighten that rule.

While the pack is missing, read-aloud falls back to system TTS. A failed
download or a hash mismatch leaves the app usable for both reading and system
TTS, and the next launch tries again.

## Rebuilding the packs

```bash
flutter build apk --release --split-per-abi
./scripts/build-engine-packs.sh
```

The script reads the libraries from the release APKs when they still contain
them. Once the Gradle excludes are in place, it rebuilds from the existing
packs instead, so the ZIPs stay reproducible. It writes both the ZIPs and the
manifest into `build/app/outputs/flutter-apk/`.

Change the `version` value in the script when a library changes and bump the
ZIP names. The manifest and the app must agree on those names.

## Verification

The instrumented test `EnginePackInstrumentedTest` downloads the pack, checks
its size and hash, extracts it and loads all three libraries. The engine tests
then synthesize with Paradee and Piper from the downloaded files. The release
APK was installed on the emulator after a data wipe and launched without the
`Rust engine unavailable` error.
