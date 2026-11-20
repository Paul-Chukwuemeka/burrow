# Neural read-aloud verification checklist

Sign-off for the offline neural reader. Mark each row only after checking it on
a device or in a test.

## User flows

| Check | Status | Device / note |
| --- | --- | --- |
| Fresh install reads aloud with no model present (system fallback) | pending | |
| Download a neural voice and see its status turn to Downloaded | pending | |
| Play a chapter with the downloaded voice | pending | |
| Pause and resume the same sentence | pending | |
| Skip to the next and previous sentence | pending | |
| Screen off for 10 minutes, audio keeps playing | pending | |
| Chapter end stops the foreground notification | pending | |
| Airplane mode: playback of a downloaded voice still works | pending | |
| Low-RAM phone selects Piper, not Paradee | pending | |
| Corrupt model file is rejected and the engine falls back | pending | |
| Delete the model and confirm the voice is no longer downloaded | pending | |
| Switch between neural and system voice mid-session | pending | |
| Change rate during playback and hear it on the next sentence | pending | |
| Pitch row is hidden for a neural voice | pending | |
| Sentence highlight follows the spoken sentence | pending | |
| Notification play, pause, next and previous work | pending | |
| Bluetooth headset starts and stops playback correctly | pending | |
| Phone call pauses, then resumes on focus gain | pending | |

## Device gate

The three-device measurement table and the gate decision live in
`spike/tts/README.md`. The gate stays open until the low, mid and flagship
rows are filled. An emulator cannot settle it.

## Test suites

Run and record here:

```bash
cd rust && cargo test
flutter test
cd android && ./gradlew :app:testDebugUnitTest
```

Results (2026-11-20):

- `cargo test`: 231 passed, 0 failed.
- `flutter test`: 875 passed, 3 failed. The failures are
  `rust_parse_parity_test.dart` (one blank-line expectation) and two
  `pdf_cover_test.dart` cases (null thumbnail). This branch changes no epub or
  pdf source. I checked the same three tests out on `main` in a separate
  worktree with a freshly built release library: they fail there too, so they
  are pre-existing.
- `:app:testDebugUnitTest`: 19 passed, 0 failed.
- Instrumented tests on the emulator: `TtsFrontendTest`, `ParadeeEngineTest`,
  `PcmPlayerTest`, `PiperEngineTest`, `NeuralSpeechTest` and `TtsSpikeTest`
  all passed.

The manual rows above stay pending: they need physical devices and human
checks, especially the screen-off, headset and phone-call cases.

## Licence check

The shipped dependency tree must contain no `espeak`, `piper-phonemize` or
`piper1-gpl`. The Rust G2P uses `misaki-rs` without its default `espeak`
feature. The Piper path feeds misaki phonemes to sherpa-onnx as codepoints.

Check with:

```bash
cd android && ./gradlew :app:dependencies --configuration releaseRuntimeClasspath | grep -i -E "espeak|piper"
cd .. && strings android/app/src/main/jniLibs/arm64-v8a/librust_lib_burrow.so | grep -i espeak
```

Expected: no dependency matches. Verified: `cargo tree -e features` and the
release runtime classpath show no espeak, piper-phonemize or piper1-gpl
package.

The `strings` grep on `librust_lib_burrow.so` does print an error-message
literal from `misaki-rs` (`espeak error for ...`) and two English words from
its lexicon (`bespeak`, `doublespeak`). These are inert strings compiled from
an error enum even with the `espeak` feature off. There are no espeak symbols
in the library: a grep for `espeak_Init`, `espeak_text_to_phonemes`,
`espeak_syndicate` and `libespeak` matches nothing. A symbol grep is the
reliable check here; the literal-string grep cannot be clean with misaki-rs.
