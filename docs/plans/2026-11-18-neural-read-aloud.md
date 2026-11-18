# Neural Read-Aloud Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the default Android system voice in Burrow read-aloud with an offline neural voice (Paradee-8M), keep screen-off playback and media controls, and fall back to Piper then system TTS when a device cannot run it.

**Architecture:** A Rust text frontend normalizes book text, runs a GPL-free G2P, and returns Kokoro token ids. A Kotlin foreground service synthesizes with ONNX Runtime and plays 24 kHz PCM through AudioTrack. The Dart sentence queue, highlight, settings, and media session stay as they are.

**Tech Stack:** Flutter/Dart 3.11, Kotlin, Rust with `cargo-ndk` and `flutter_rust_bridge` 2.13, ONNX Runtime Android, `misaki-rs`, JUnit, `cargo test`, `flutter test`.

**Spec:** `docs/read-aloud-tts-research.md`

## Global Constraints

- Android only. iOS is out of scope.
- Synthesis must work offline with no account, key, or network call at runtime.
- Keep the `ReadAloudEngine` interface in `lib/services/read_aloud_platform.dart`.
- Keep the foreground service, media session, audio focus, notification, skip, and sentence completion events.
- No GPL code in the shipped APK. Do not add `espeak-ng`, `piper-phonemize`, or `piper1-gpl`.
- Primary model: Paradee-8M v1.3 int8, Apache 2.0, 8.5 MB, 24 kHz, 7.88M params.
- Fallback model: one Piper VITS medium voice with a public-domain `MODEL_CARD`.
- Final fallback: Android system TTS.
- Neural voice ids use the prefix `neural:`. System voice ids stay raw.
- English voices: `af_heart` (US female), `bf_isabella` (UK female), `am_puck` (US male), `bm_fable` (UK male). Voice indexes 0 to 3.
- Paradee inputs: `input_ids` int64 `[1, T]`, `speed` float32 `[1]`, `voice` int64 `[1]`. `T` includes one 0 pad token at each end and must not exceed 512.
- Paradee output: `waveform` float32 `[1, samples]` at 24 kHz.
- Rate maps to Paradee `speed`. Pitch is hidden for neural voices. Do not fake pitch by resampling.
- Model storage: `filesDir/tts/paradee-8m-v1.3/`. Verify SHA-256 before use.
- Fallback order is Paradee, then Piper, then system TTS. The active engine is always visible in the UI.
- Run Gradle commands from `android/`. Run Rust commands from `rust/`. Run Flutter commands from the repo root.

## Review Focus

- Book text with years, currency, ordinals, times, and abbreviations. `1969`, `$5.99`, `Chapter 12`, `Dr.` must not be dropped or read as bare digits.
- Unknown names and coined words. They must be spelled or flagged, never silently removed.
- Sentences that exceed 512 phoneme ids. Split at word boundaries, never mid-word.
- Screen-off playback for a full chapter. The service, not the Dart isolate, must drive synthesis after the first sentence.
- A missing, corrupt, or undownloaded model. The service must fall back cleanly and never deadlock or keep a silent notification.

---

### Task 0: Device spike and decision gate

**Files:**
- Create: `spike/tts/README.md`
- Create: `android/app/src/androidTest/kotlin/com/paulchukwuemeka/burrow/tts/TtsSpikeTest.kt`

**Interfaces:**
- Consumes: the Paradee int8 model and one Piper medium voice.
- Produces: a measured RTF, first-audio latency, and peak memory table for low, mid, and flagship Android phones.

- [ ] **Step 1: Write the spike README**

State the three test devices, the model files, the text sample (one 2,000 word chapter), and the metrics to record: warm RTF, first-audio latency, peak memory, and thermal status after 10 minutes.

- [ ] **Step 2: Build the harness**

An instrumented test that loads Paradee, phonemizes a fixed chapter with `misaki-rs`, synthesizes sentence by sentence, and sums audio seconds and wall seconds. Repeat with Piper medium. Run it from `android/` with:

```bash
./gradlew :app:connectedDebugAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.TtsSpikeTest
```

- [ ] **Step 3: Run on all three devices**

Record results in the README. Include the device model, SoC, RAM, Android version, and whether the run was on battery.

- [ ] **Step 4: Apply the gate**

Go to Task 1 only if the mid-range device holds RTF <= 0.5 and peak memory <= 300 MB for Paradee. If it does not, skip Task 6, make Piper the primary engine in Task 9, and keep the same frontend and service shape.

- [ ] **Step 5: Commit**

```bash
git add spike/tts
git commit -m "spike: benchmark Paradee and Piper on target Android devices"
```

---

### Task 1: Rust number and symbol normalization

**Files:**
- Create: `rust/src/tts/mod.rs`
- Create: `rust/src/tts/normalize.rs`
- Create: `rust/tests/tts_normalize.rs`
- Modify: `rust/Cargo.toml`
- Modify: `rust/src/lib.rs`

**Interfaces:**
- Consumes: nothing.
- Produces: `pub fn normalize_for_speech(text: &str) -> String`.

- [ ] **Step 1: Add the module and the failing test**

Add `pub mod tts;` to `rust/src/lib.rs`. Create `rust/src/tts/mod.rs` with `pub mod normalize;`.

Create `rust/tests/tts_normalize.rs`:

```rust
use rust_lib_burrow::tts::normalize::normalize_for_speech;

#[test]
fn expands_years_currency_and_titles() {
    assert_eq!(
        normalize_for_speech("In 1969, Dr. Smith paid $5.99."),
        "In nineteen sixty nine, Doctor Smith paid five dollars and ninety nine cents."
    );
    assert_eq!(
        normalize_for_speech("See Chapter 12."),
        "See Chapter twelve."
    );
}

#[test]
fn expands_chapter_and_time() {
    assert_eq!(normalize_for_speech("Chapter 12 at 12:30"), "Chapter twelve at twelve thirty");
}

#[test]
fn leaves_plain_words_alone() {
    assert_eq!(normalize_for_speech("The burrow was quiet."), "The burrow was quiet.");
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `cd rust && cargo test --test tts_normalize`
Expected: FAIL because `tts` or `normalize_for_speech` does not exist.

- [ ] **Step 3: Implement `normalize_for_speech`**

Add `num2words = "0.4"` to `rust/Cargo.toml`. In `normalize.rs`, apply ordered rules:

1. Expand `Mr.`, `Mrs.`, `Ms.`, `Dr.`, `St.` only when followed by a capitalised name.
2. Expand currency `$N` and `$N.NN` to dollars and cents.
3. Expand percentages, ordinals, times, and chapter/verse numbers.
4. Expand years from 1000 to 2099 as pairs, for example `1969` to `nineteen sixty nine`.
5. Leave other numbers to `num2words`.

Keep the function pure and allocation-light. Do not lowercase the whole string.

- [ ] **Step 4: Run the test to verify it passes**

Run: `cd rust && cargo test --test tts_normalize`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add rust/Cargo.toml rust/src/lib.rs rust/src/tts rust/tests/tts_normalize.rs
git commit -m "feat(rust): normalize numbers and symbols for speech"
```

---

### Task 2: Rust G2P and token mapping

**Files:**
- Create: `rust/src/tts/g2p.rs`
- Create: `rust/src/tts/fallback.rs`
- Create: `rust/assets/kokoro_tokens.json`
- Create: `rust/tests/tts_g2p.rs`
- Modify: `rust/Cargo.toml`
- Modify: `rust/src/tts/mod.rs`

**Interfaces:**
- Consumes: `normalize_for_speech` from Task 1.
- Produces:

```rust
pub struct PhonemeWord { pub text: String, pub token_ids: Vec<i32> }
pub struct PhonemeSentence { pub text: String, pub words: Vec<PhonemeWord> }
pub fn phonemize(text: &str, british: bool) -> Result<Vec<PhonemeSentence>, String>;
```

- [ ] **Step 1: Write the failing test**

Create `rust/tests/tts_g2p.rs`:

```rust
use rust_lib_burrow::tts::g2p::phonemize;

#[test]
fn phonemizes_a_sentence_into_word_tokens() {
    let sentences = phonemize("Hello, world!", false).unwrap();
    assert_eq!(sentences.len(), 1);
    assert!(sentences[0].words.len() >= 2);
    assert!(sentences[0].words.iter().all(|w| !w.token_ids.is_empty()));
    assert!(sentences[0].words.iter().flat_map(|w| &w.token_ids).all(|id| *id > 0));
}

#[test]
fn splits_two_sentences() {
    let sentences = phonemize("One. Two!", false).unwrap();
    assert_eq!(sentences.len(), 2);
}

#[test]
fn unknown_words_are_not_dropped() {
    let sentences = phonemize("qzxwv", false).unwrap();
    assert_eq!(sentences[0].words.len(), 1);
    assert!(!sentences[0].words[0].token_ids.is_empty());
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `cd rust && cargo test --test tts_g2p`
Expected: FAIL because `phonemize` does not exist.

- [ ] **Step 3: Implement `phonemize`**

Add `misaki-rs = { version = "0.9.0", default-features = false }` to `rust/Cargo.toml`.

- Create a `G2P` per dialect once and reuse it. `G2P::new(Language::EnglishUS)` and `G2P::new(Language::EnglishGB)`.
- Split the normalized text into sentences with the existing reader rules. Keep punctuation.
- For each sentence, call `g2p.g2p(sentence)`.
- Map the returned token strings to ids using `kokoro_tokens.json` with `include_str!`. Generate that file from the `vocab` object in Paradee's `config.json`; do not hand-write it.
- Group tokens into words using the G2P token boundaries or whitespace in the phoneme string.
- If a token has no id, skip it and record a warning. If a word produces no ids, use `SpellingFallback` from `fallback.rs`.

`fallback.rs` implements `misaki_rs::Fallback` and maps each ASCII letter to a short phoneme string, then to ids. This guarantees unknown words are audible.

- [ ] **Step 4: Run the test to verify it passes**

Run: `cd rust && cargo test --test tts_g2p`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add rust/Cargo.toml rust/assets/kokoro_tokens.json rust/src/tts rust/tests/tts_g2p.rs
git commit -m "feat(rust): add G2P and Kokoro token mapping"
```

---

### Task 3: Rust chunker for the 512-token limit

**Files:**
- Create: `rust/src/tts/chunk.rs`
- Create: `rust/tests/tts_chunk.rs`
- Modify: `rust/src/tts/mod.rs`

**Interfaces:**
- Consumes: `PhonemeSentence` and `PhonemeWord` from Task 2.
- Produces: `pub fn chunk_sentence(sentence: PhonemeSentence, max_ids: usize) -> Vec<PhonemeSentence>`.

- [ ] **Step 1: Write the failing test**

Create `rust/tests/tts_chunk.rs`:

```rust
use rust_lib_burrow::tts::chunk::chunk_sentence;
use rust_lib_burrow::tts::g2p::{PhonemeSentence, PhonemeWord};

fn word(text: &str, n: usize) -> PhonemeWord {
    PhonemeWord { text: text.into(), token_ids: vec![1; n] }
}

#[test]
fn splits_only_between_words() {
    let sentence = PhonemeSentence {
        text: "a b c".into(),
        words: vec![word("a", 300), word("b", 300), word("c", 300)],
    };
    let chunks = chunk_sentence(sentence, 512);
    assert_eq!(chunks.len(), 3);
    assert_eq!(chunks.iter().map(|c| c.words.len()).collect::<Vec<_>>(), vec![1, 1, 1]);
}

#[test]
fn packs_words_until_the_limit() {
    let sentence = PhonemeSentence {
        text: "a b c d".into(),
        words: vec![word("a", 200), word("b", 200), word("c", 200), word("d", 200)],
    };
    let chunks = chunk_sentence(sentence, 512);
    assert_eq!(chunks.iter().map(|c| c.words.len()).collect::<Vec<_>>(), vec![2, 2]);
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `cd rust && cargo test --test tts_chunk`
Expected: FAIL because `chunk_sentence` does not exist.

- [ ] **Step 3: Implement `chunk_sentence`**

Greedily add words while the running id count plus the next word is `<= max_ids`. Always include at least one word. If a single word exceeds `max_ids`, split its ids into consecutive slices and keep the text on the first slice. Preserve order and sentence text.

- [ ] **Step 4: Run the test to verify it passes**

Run: `cd rust && cargo test --test tts_chunk`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add rust/src/tts/chunk.rs rust/src/tts/mod.rs rust/tests/tts_chunk.rs
git commit -m "feat(rust): chunk sentences at word boundaries"
```

---

### Task 4: Rust API for the frontend

**Files:**
- Create: `rust/src/api/tts.rs`
- Modify: `rust/src/api/mod.rs`
- Create: `rust/tests/tts_api.rs`

**Interfaces:**
- Consumes: `normalize_for_speech`, `phonemize`, `chunk_sentence`.
- Produces:

```rust
pub struct TtsChunk { pub text: String, pub token_ids: Vec<i32> }
pub fn phonemize_chapter(text: String, british: bool) -> Result<Vec<TtsChunk>, String>;
pub fn phonemize_sentence(text: String, british: bool) -> Result<Vec<TtsChunk>, String>;
```

- [ ] **Step 1: Write the failing test**

Create `rust/tests/tts_api.rs`:

```rust
use rust_lib_burrow::api::tts::phonemize_chapter;

#[test]
fn chapter_returns_ordered_chunks_within_the_limit() {
    let chunks = phonemize_chapter("One. Two!".into(), false).unwrap();
    assert_eq!(chunks.len(), 2);
    assert!(chunks.iter().all(|c| c.token_ids.len() <= 512));
    assert!(chunks.iter().all(|c| !c.token_ids.is_empty()));
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `cd rust && cargo test --test tts_api`
Expected: FAIL because the API does not exist.

- [ ] **Step 3: Implement the API**

Add `pub mod tts;` to `rust/src/api/mod.rs`. The chapter function normalizes, phonemizes, chunks each sentence, and flattens in order. The sentence function does the same for one sentence. Both return a readable error on empty or invalid input.

- [ ] **Step 4: Regenerate the Dart bindings**

Run: `flutter_rust_bridge_codegen generate`
Expected: `lib/src/rust/api/tts.dart` and updated `frb_generated` files.

- [ ] **Step 5: Run the tests and analyzer**

Run: `cd rust && cargo test --test tts_api` and `flutter analyze`
Expected: PASS and no new analyzer errors.

- [ ] **Step 6: Commit**

```bash
git add rust/src/api lib/src/rust
git commit -m "feat(rust): expose phonemize API to Flutter"
```

---

### Task 5: JNI bridge for the foreground service

**Files:**
- Create: `rust/src/jni.rs`
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/TtsFrontend.kt`
- Create: `android/app/src/androidTest/kotlin/com/paulchukwuemeka/burrow/tts/TtsFrontendTest.kt`
- Modify: `rust/Cargo.toml`
- Modify: `rust/src/lib.rs`
- Modify: `android/app/build.gradle.kts`

**Interfaces:**
- Consumes: `phonemize_sentence` from Task 4.
- Produces: `TtsFrontend.phonemize(text: String, british: Boolean): Array<IntArray>`.

- [ ] **Step 1: Add the JNI test**

Create the instrumented test:

```kotlin
@Test
fun phonemize_returns_chunks() {
    val chunks = TtsFrontend.phonemize("Hello, world!", false)
    assertTrue(chunks.isNotEmpty())
    assertTrue(chunks.all { it.isNotEmpty() })
}
```

- [ ] **Step 2: Run it to verify it fails**

Run from `android/`: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.TtsFrontendTest`
Expected: FAIL because `TtsFrontend` does not exist.

- [ ] **Step 3: Implement the Kotlin wrapper**

```kotlin
object TtsFrontend {
    init { System.loadLibrary("rust_lib_burrow") }
    external fun nativePhonemize(text: String, british: Boolean): Array<IntArray>
    fun phonemize(text: String, british: Boolean): Array<IntArray> =
        nativePhonemize(text, british)
}
```

- [ ] **Step 4: Implement the Rust JNI function**

Add `jni = "0.21"` to `rust/Cargo.toml` and `mod jni;` to `rust/src/lib.rs`. Export:

```rust
#[no_mangle]
pub extern "system" fn Java_com_paulchukwuemeka_burrow_tts_TtsFrontend_nativePhonemize(
    env: JNIEnv,
    _class: JClass,
    text: JString,
    british: jboolean,
) -> jobjectArray
```

Convert the Java string, call `phonemize_sentence`, build a `jobjectArray` of `jintArray`, and return an empty array on error. Wrap the body in `std::panic::catch_unwind`.

- [ ] **Step 5: Run the test to verify it passes**

Run from `android/`: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.TtsFrontendTest`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add rust/Cargo.toml rust/src/lib.rs rust/src/jni.rs android/app/src
git commit -m "feat(android): bridge Rust G2P into the service"
```

---

### Task 6: Paradee ONNX engine

**Files:**
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/ParadeeEngine.kt`
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/ParadeeInputs.kt`
- Create: `android/app/src/test/kotlin/com/paulchukwuemeka/burrow/tts/ParadeeInputsTest.kt`
- Create: `android/app/src/androidTest/kotlin/com/paulchukwuemeka/burrow/tts/ParadeeEngineTest.kt`
- Modify: `android/app/build.gradle.kts`

**Interfaces:**
- Consumes: token ids from `TtsFrontend`.
- Produces:

```kotlin
class ParadeeEngine(modelPath: String, threads: Int = 4) : Closeable {
    val sampleRate: Int
    fun synthesize(tokenIds: IntArray, voice: Int, speed: Float): FloatArray
    override fun close()
}
```

- [ ] **Step 1: Write the failing input test**

```kotlin
@Test
fun pads_and_caps_the_token_ids() {
    val input = ParadeeInputs.build(IntArray(600) { 1 }, voice = 0, speed = 1.0f)
    assertEquals(512, input.ids.size)
    assertEquals(0L, input.ids.first())
    assertEquals(0L, input.ids.last())
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./gradlew :app:testDebugUnitTest --tests "*ParadeeInputsTest*"`
Expected: FAIL because `ParadeeInputs` does not exist.

- [ ] **Step 3: Implement `ParadeeInputs` and `ParadeeEngine`**

Add `implementation("com.microsoft.onnxruntime:onnxruntime-android:1.23.2")`, `testImplementation("junit:junit:4.13.2")`, and `androidTestImplementation("androidx.test.ext:junit:1.2.1")` to `android/app/build.gradle.kts`.

`ParadeeInputs.build` pads with one 0 at each end and caps at 512. `ParadeeEngine` creates an `OrtEnvironment` and `OrtSession`, runs the graph with `OnnxTensor` inputs, and returns the first output as `FloatArray`. Set `sampleRate = 24000`.

- [ ] **Step 4: Run the unit test**

Run: `./gradlew :app:testDebugUnitTest --tests "*ParadeeInputsTest*"`
Expected: PASS.

- [ ] **Step 5: Run the device test**

Push the model to the device first: `adb push paradee_int8.onnx /data/local/tmp/paradee_int8.onnx`. Read the path in the test from an instrumentation argument or that fixed path.

Run from `android/`: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.ParadeeEngineTest`
Expected: PASS and the synthesized sample count is greater than zero.

- [ ] **Step 6: Commit**

```bash
git add android/app/build.gradle.kts android/app/src
git commit -m "feat(android): add Paradee ONNX engine"
```

---

### Task 7: PCM player and playback state

**Files:**
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/PcmPlayer.kt`
- Create: `android/app/src/test/kotlin/com/paulchukwuemeka/burrow/tts/PcmPlayerStateTest.kt`

**Interfaces:**
- Consumes: 24 kHz mono `FloatArray` from `ParadeeEngine`.
- Produces:

```kotlin
class PcmPlayer(sampleRate: Int) : Closeable {
    fun play(samples: FloatArray, onDone: () -> Unit)
    fun pause()
    fun resume()
    fun stop()
    override fun close()
}
```

- [ ] **Step 1: Write the failing state test**

Extract the pure state machine into `PcmPlayerState`:

```kotlin
@Test
fun stop_from_playing_is_idempotent() {
    val state = PcmPlayerState()
    state.start()
    state.stop()
    state.stop()
    assertEquals(PcmPlayerState.Idle, state.current)
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./gradlew :app:testDebugUnitTest --tests "*PcmPlayerStateTest*"`
Expected: FAIL.

- [ ] **Step 3: Implement the player**

Use `AudioTrack` with `ENCODING_PCM_FLOAT`, mono, 24 kHz, `USAGE_ASSISTANCE_ACCESSIBILITY`, `CONTENT_TYPE_SPEECH`. Write in 100 ms chunks. Call `onDone` from a background thread when the buffer drains and the last write completes. Keep volume and focus handling in the caller.

- [ ] **Step 4: Run the test and a manual device check**

Run: `./gradlew :app:testDebugUnitTest --tests "*PcmPlayerStateTest*"` and play a 3 second sample on a device.
Expected: PASS and audible speech with no click at the end.

- [ ] **Step 5: Commit**

```bash
git add android/app/src
git commit -m "feat(android): add AudioTrack PCM player"
```

---

### Task 7A: Piper fallback engine

**Files:**
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/PiperEngine.kt`
- Create: `android/app/src/androidTest/kotlin/com/paulchukwuemeka/burrow/tts/PiperEngineTest.kt`
- Create: `android/app/libs/sherpa-onnx-2.0.1.aar`
- Modify: `android/app/build.gradle.kts`
- Modify: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/TtsModelManager.kt`

**Interfaces:**
- Consumes: the Piper voice directory from `TtsModelManager`.
- Produces:

```kotlin
class PiperEngine(modelDir: String, threads: Int = 2) : Closeable {
    val sampleRate: Int
    fun synthesize(text: String, speed: Float): FloatArray
    override fun close()
}
```

- [ ] **Step 1: Add the AAR and the failing device test**

Download `sherpa-onnx-2.0.1.aar` from the sherpa-onnx release and put it in `android/app/libs/`. Add `implementation(files("libs/sherpa-onnx-2.0.1.aar"))` to `android/app/build.gradle.kts`.

Create the instrumented test:

```kotlin
@Test
fun piper_synthesizes_audio() {
    val engine = PiperEngine(piperVoiceDir())
    assertTrue(engine.synthesize("Hello.", 1.0f).isNotEmpty())
    engine.close()
}
```

- [ ] **Step 2: Run it to verify it fails**

Run from `android/`: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.PiperEngineTest`
Expected: FAIL because `PiperEngine` does not exist.

- [ ] **Step 3: Implement `PiperEngine`**

Wrap the sherpa-onnx `OfflineTts` Kotlin API. Configure `vits` with the model, tokens, and lexicon paths. Use `generate(text, sid = 0, speed)`. Return the first channel as `FloatArray` and set `sampleRate` from the engine.

Add the Piper voice to `TtsModelManager`: `vits-piper-en_US-ljspeech-medium-int8`, public-domain `MODEL_CARD`, same download and SHA-256 rules. The model directory is `filesDir/tts/piper-ljspeech-medium/`.

- [ ] **Step 4: Run the test to verify it passes**

Push the Piper voice directory to the device first, or download it with `TtsModelManager`. Read the directory in the test from an instrumentation argument.

Run from `android/`: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.PiperEngineTest`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add android/app/build.gradle.kts android/app/libs android/app/src
git commit -m "feat(android): add Piper fallback engine"
```

---

### Task 8: Model download and verification

**Files:**
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/TtsModelManager.kt`
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/ParadeeManifest.kt`
- Create: `android/app/src/test/kotlin/com/paulchukwuemeka/burrow/tts/TtsModelManagerTest.kt`

**Interfaces:**
- Consumes: a `Downloader` interface.
- Produces:

```kotlin
interface Downloader {
    fun download(url: String, dest: File, onProgress: (Long, Long) -> Unit): Boolean
}
class TtsModelManager(rootDir: File, downloader: Downloader) {
    fun status(voiceId: String): ModelStatus
    fun download(voiceId: String, onProgress: (Long, Long) -> Unit): Boolean
    fun delete(voiceId: String): Boolean
    fun modelDir(voiceId: String): File
}
```

The service constructs it with `File(filesDir, "tts")`, so the manager stays testable on the JVM.

- [ ] **Step 1: Write the failing test**

```kotlin
@get:Rule val tmp = TemporaryFolder()

@Test
fun rejects_a_file_with_the_wrong_hash() {
    val manager = TtsModelManager(tmp.root, fakeDownloader("bad"))
    assertFalse(manager.download("neural:af_heart") { _, _ -> })
    assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./gradlew :app:testDebugUnitTest --tests "*TtsModelManagerTest*"`
Expected: FAIL.

- [ ] **Step 3: Implement the manager**

`ParadeeManifest` pins the URL, byte size, SHA-256, and voice list. Implement `HttpDownloader` with `HttpURLConnection`, a resume offset, and a progress callback. Download to a `.part` file, verify the hash, then rename to `paradee_int8.onnx`. Store under `filesDir/tts/paradee-8m-v1.3/`. A partial or corrupt file returns `ModelStatus.Missing`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `./gradlew :app:testDebugUnitTest --tests "*TtsModelManagerTest*"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add android/app/src
git commit -m "feat(android): download and verify the neural voice model"
```

---

### Task 9: Device capability and first-use benchmark

**Files:**
- Create: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/tts/DeviceCapability.kt`
- Create: `android/app/src/test/kotlin/com/paulchukwuemeka/burrow/tts/DeviceCapabilityTest.kt`

**Interfaces:**
- Consumes: `ParadeeEngine`.
- Produces:

```kotlin
enum class EngineKind { PARADEE, PIPER, SYSTEM }
fun chooseEngine(totalRamMb: Long, abi: String, measuredRtf: Double?): EngineKind
```

- [ ] **Step 1: Write the failing test**

```kotlin
@Test
fun low_ram_skips_paradee() {
    assertEquals(EngineKind.PIPER, chooseEngine(2048, "arm64-v8a", 0.2))
}

@Test
fun slow_rtf_skips_paradee() {
    assertEquals(EngineKind.PIPER, chooseEngine(6144, "arm64-v8a", 0.9))
}

@Test
fun capable_device_uses_paradee() {
    assertEquals(EngineKind.PARADEE, chooseEngine(6144, "arm64-v8a", 0.3))
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./gradlew :app:testDebugUnitTest --tests "*DeviceCapabilityTest*"`
Expected: FAIL.

- [ ] **Step 3: Implement the rule**

`PARADEE` requires arm64, at least 3 GB RAM, and a measured RTF of 0.8 or lower. Otherwise choose `PIPER`, then `SYSTEM` if Piper is unavailable. Measure RTF once on first playback and cache it in shared preferences.

- [ ] **Step 4: Run the test to verify it passes**

Run: `./gradlew :app:testDebugUnitTest --tests "*DeviceCapabilityTest*"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add android/app/src
git commit -m "feat(android): gate the neural engine by device capability"
```

---

### Task 10: Service integration and fallback chain

**Files:**
- Modify: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/ReadAloudService.kt`
- Modify: `android/app/src/main/kotlin/com/paulchukwuemeka/burrow/MainActivity.kt`
- Create: `android/app/src/test/kotlin/com/paulchukwuemeka/burrow/tts/EngineSelectionTest.kt`

**Interfaces:**
- Consumes: `TtsFrontend`, `ParadeeEngine`, `PiperEngine`, `PcmPlayer`, `TtsModelManager`, `DeviceCapability`, `EngineKind`.
- Produces: `ReadAloudService` accepts `EXTRA_ENGINE` (`paradee`, `piper`, `system`) and `EXTRA_VOICE_ID`.

```kotlin
class EngineChain(paradeeAvailable: Boolean, piperAvailable: Boolean) {
    fun start(): EngineKind
    fun next(current: EngineKind): EngineKind?
}
```

- [ ] **Step 1: Write the failing selection test**

```kotlin
@Test
fun falls_back_to_system_when_the_model_is_missing() {
    val chain = EngineChain(paradeeAvailable = false, piperAvailable = false)
    assertEquals(EngineKind.SYSTEM, chain.start())
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./gradlew :app:testDebugUnitTest --tests "*EngineSelectionTest*"`
Expected: FAIL.

- [ ] **Step 3: Implement the neural path**

In `ReadAloudService`:

- On `ACTION_SPEAK`, read the engine and voice.
- For Paradee: phonemize with `TtsFrontend`, synthesize each chunk, play with `PcmPlayer`, and send `utteranceCompleted` after the last chunk.
- For Piper: call `PiperEngine.synthesize(text, speed)` and play the returned samples.
- On any error, send `utteranceError`, release the neural resources, and retry the same text with the next engine.
- Keep the existing `TextToSpeech` path untouched as `system`.
- Send a new `engineChanged` event to Flutter when the fallback engages, and handle it in `ReadAloudPlatform._handleCall` in `lib/services/read_aloud_platform.dart`.

In `MainActivity`, route `setVoice` by prefix. `neural:` stores the neural voice and engine. A raw name stores the system voice and engine.

- [ ] **Step 4: Run the unit test and a manual screen-off test**

Run: `./gradlew :app:testDebugUnitTest --tests "*EngineSelectionTest*"`.

Manual: play a chapter, lock the screen, wait 5 minutes, confirm audio continues and the notification controls work.

- [ ] **Step 5: Commit**

```bash
git add android/app/src
git commit -m "feat(android): synthesize read-aloud with neural voices and fallbacks"
```

---

### Task 11: Dart neural platform and voice catalogue

**Files:**
- Create: `lib/services/neural_tts_platform.dart`
- Create: `lib/models/neural_voice.dart`
- Create: `test/neural_tts_platform_test.dart`
- Modify: `lib/services/read_aloud_platform.dart`

**Interfaces:**
- Consumes: the `burrow/neural_tts` method channel from Task 10.
- Produces:

```dart
enum ReadAloudEngineKind { system, neural }

class NeuralVoice {
  const NeuralVoice({required this.id, required this.label, required this.downloaded});
  final String id;
  final String label;
  final bool downloaded;
}

class NeuralTtsPlatform {
  Future<List<NeuralVoice>> listVoices();
  Future<bool> downloadVoice(String id);
  Future<bool> deleteVoice(String id);
  Future<ReadAloudEngineKind> activeEngine();
}
```

`ReadAloudVoice` gains `ReadAloudEngineKind engine` and `bool downloaded`, both with defaults that preserve existing callers.

- [ ] **Step 1: Write the failing test**

```dart
test('parses the neural voice catalogue', () async {
  final platform = NeuralTtsPlatform(channel: fakeChannel);
  final voices = await platform.listVoices();
  expect(voices.map((v) => v.id), contains('neural:af_heart'));
  expect(voices.first.downloaded, isTrue);
});
```

- [ ] **Step 2: Run it to verify it fails**

Use `TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler` to answer the `burrow/neural_tts` calls.

Run: `flutter test test/neural_tts_platform_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement the platform and extend `ReadAloudVoice`**

Add optional `engine` and `downloaded` fields to `ReadAloudVoice` with defaults that preserve existing callers. Parse them from the channel map. The voice picker uses `neural:` ids.

- [ ] **Step 4: Run the test to verify it passes**

Run: `flutter test test/neural_tts_platform_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib test
git commit -m "feat: add neural voice catalogue to Flutter"
```

---

### Task 12: Settings, voice picker, and pitch visibility

**Files:**
- Create: `lib/widgets/read_aloud_settings_section.dart`
- Modify: `lib/widgets/settings_sheet.dart`
- Modify: `lib/widgets/read_aloud_card.dart`
- Modify: `lib/models/reader_settings.dart`
- Modify: `lib/screens/reader_screen.dart`
- Create: `test/read_aloud_voice_picker_test.dart`

**Interfaces:**
- Consumes: `NeuralTtsPlatform`, `ReadAloudVoice`, `ReadAloudEngineKind`.
- Produces: `ReadAloudSettingsSection` with `settings`, `voices`, `onEngineChanged`, `onVoiceChanged`, `onPitchChanged`, and `onDownloadVoice`. Persisted `readAloudEngine` and `readAloudVoice` values.

- [ ] **Step 1: Write the failing widget test**

```dart
testWidgets('neural voices appear in the picker and pitch is hidden', (tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ReadAloudSettingsSection(
        settings: ReaderSettings(readAloudEngine: ReadAloudEngineKind.neural),
        voices: const [
          ReadAloudVoice(name: 'neural:af_heart', label: 'Heart (US)', engine: ReadAloudEngineKind.neural),
        ],
        onEngineChanged: (_) {},
        onVoiceChanged: (_) {},
        onPitchChanged: (_) {},
        onDownloadVoice: (_) async => true,
      ),
    ),
  );
  expect(find.text('Heart (US)'), findsOneWidget);
  expect(find.text('Pitch'), findsNothing);
});
```

If `test/read_aloud_card_test.dart` already exists in your branch, update it for the new `showPitch` parameter instead of deleting it.

- [ ] **Step 2: Run it to verify it fails**

Run: `flutter test test/read_aloud_voice_picker_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement the UI**

Add `readAloudEngine` to `ReaderSettings` with JSON round-trip and a default of `system`. In the settings sheet and card, group voices under "Neural" and "System". Hide the pitch row when the selected voice is neural. Show a download button for voices that are not downloaded, with progress. On download failure, keep the system voice selected and show a toast.

- [ ] **Step 4: Run the test to verify it passes**

Run: `flutter test test/read_aloud_voice_picker_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib test
git commit -m "feat: add neural voice picker and engine setting"
```

---

### Task 13: Fallback UX and state

**Files:**
- Modify: `lib/screens/reader_screen.dart`
- Modify: `lib/controllers/read_aloud_player.dart`
- Create: `test/read_aloud_fallback_test.dart`

**Interfaces:**
- Consumes: `engineChanged` events from Task 10.
- Produces: `ReadAloudPlayer({required ReadAloudEngine engine, ReadAloudEngine? fallback})`, `ReadAloudEngineKind get activeEngine`, and `String? get fallbackMessage`. The player reports the fallback so the screen can show a one-time toast.

- [ ] **Step 1: Write the failing test**

```dart
test('neural failure switches to the system voice and reports it', () async {
  final player = ReadAloudPlayer(engine: failingNeuralEngine, fallback: systemEngine);
  await player.start('One.', startOffset: 0);
  expect(player.activeEngine, ReadAloudEngineKind.system);
  expect(player.fallbackMessage, isNotNull);
});
```

- [ ] **Step 2: Run it to verify it fails**

Run: `flutter test test/read_aloud_fallback_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement the fallback**

Hold both engines in `ReadAloudPlayer`. On a neural `utteranceError`, rebind the callbacks to the fallback engine, set `activeEngine` to `system`, speak the current sentence on the fallback, and continue the session there. Post a one-time toast through `fallbackMessage`. Do not write the fallback to settings, so a fixed download restores the neural voice on the next launch.

- [ ] **Step 4: Run the test to verify it passes**

Run: `flutter test test/read_aloud_fallback_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib test
git commit -m "feat: fall back to system TTS when the neural voice fails"
```

---

### Task 14: End-to-end verification

**Files:**
- Create: `docs/superpowers/plans/2026-11-18-neural-read-aloud-checklist.md`

**Interfaces:**
- Consumes: the whole feature.
- Produces: a signed-off checklist.

- [ ] **Step 1: Write the checklist**

Cover: fresh install, no model, download, play, pause, resume, skip, screen off for 10 minutes, chapter end, airplane mode, low-RAM device, corrupt model, delete model, voice switch, rate change, pitch row hidden, highlight follows, notification actions, Bluetooth headset, phone call interruption.

- [ ] **Step 2: Run the checklist on three devices**

Low, mid, and flagship. Record the engine chosen on each.

- [ ] **Step 3: Run the full test suites**

```bash
cd rust && cargo test
flutter test
./gradlew :app:testDebugUnitTest
```

Expected: all pass.

- [ ] **Step 4: Review the diff**

Check that no `espeak`, `piper-phonemize`, or `piper1-gpl` appears in the Gradle dependency tree or the built `.so`:

```bash
cd android && ./gradlew :app:dependencies --configuration releaseRuntimeClasspath | grep -i -E "espeak|piper"
cd .. && strings android/app/src/main/jniLibs/arm64-v8a/librust_lib_burrow.so | grep -i espeak
```

Expected: no matches.

- [ ] **Step 5: Commit**

```bash
git add docs/superpowers/plans/2026-11-18-neural-read-aloud-checklist.md
git commit -m "docs: add neural read-aloud verification checklist"
```
