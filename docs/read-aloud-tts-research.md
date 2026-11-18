# Read-aloud TTS research and decision

Status: research complete, decision proposed
Date: 2026-11-18
Scope: Android only. Burrow does not ship read-aloud on iOS yet.

## Recommendation in one paragraph

Ship **Paradee-8M v1.3** as the primary neural voice, **Piper VITS** as the
low-end fallback, and **Android system TTS** as the final fallback. Do not make
Kokoro-82M the default. Kokoro has the best voice, but field data shows it runs
slower than real time on typical Android phones and needs 500 to 900 MB of RAM.
Paradee is distilled from Kokoro, scores almost as high on naturalness, is 8.5 MB,
and runs many times faster than real time. The cost is a text-to-phoneme
frontend and an on-device spike before the decision is final.

## Why this replaces the earlier plan

The earlier plan in this session assumed Kokoro int8 was the best fit because it
is the most natural small open model. That is true on a laptop. It is not true on
a phone.

Observed real-time factor (RTF) on Android. Lower is better. RTF below 1 means
the phone makes audio faster than it plays it.

| Engine | Android RTF | Source and conditions |
|---|---|---|
| Android system TTS | 0.058 | Galaxy S10, 4 threads |
| Piper low/medium | 0.076 to 0.247 | Galaxy S10 test and 297 production installs |
| Matcha | 0.135 | Galaxy S10, 4 threads |
| Supertonic 3 | 0.79 median, 2.51 at p90 | 247 production installs |
| Kokoro | 1.13 | Galaxy S10, 4 threads |
| Kokoro int8 multi-lang | 2.42 | Galaxy S10, 4 threads |
| Kokoro | 3.48 median, 5.26 at p90 | 63 production installs |
| Kokoro on Snapdragon 8 Gen 3 with QNN | 0.29 generator only, 1.08 whole session | Galaxy S24 Ultra, NPU path |

A typical phone cannot sustain Kokoro on CPU. A flagship with a tuned NPU can,
but that is a small slice of the install base and a large engineering cost.

## Current implementation

The shipped read-aloud feature is Android system TTS. The important parts:

- `lib/controllers/read_aloud_player.dart` owns the sentence queue and advances
  on one utterance completion at a time.
- `lib/services/read_aloud_platform.dart` defines the `ReadAloudEngine`
  interface: speak, stop, rate, pitch, list voices, set voice, media metadata,
  and callbacks.
- `android/.../ReadAloudService.kt` owns `TextToSpeech`, the media session, audio
  focus, the foreground notification, and screen-off playback.
- `android/.../MainActivity.kt` forwards commands and keeps settings.

This is a good shape. The engine is already isolated. A neural engine can replace
`TextToSpeech` inside the service without touching the queue, settings, media
session, or notification.

The current feature has sentence-level highlight, play/pause, skip by sentence,
speed, pitch, and system voice selection. All of that must survive the change.

## Product constraints

From `ROADMAP.md`:

1. Help someone finish a book they are already reading.
2. Work offline, with no account.
3. Stay out of the way when unused.

The reader is Android first, minimal, fast, and local-first. That rules out cloud
voices and any engine that needs an account or an internet check to speak.

The roadmap already commits to "no cloud voice". This research keeps that.

## Candidate landscape

| Option | Params | Download | Naturalness | Android speed | Memory | License | Maturity |
|---|---|---|---|---|---|---|---|
| Android system TTS | n/a | 0 MB | Depends on device | Fastest | Small | Device terms | High |
| Piper VITS low/medium | 16 M | 12 to 25 MB | Good | 0.08 to 0.25 RTF | 200 to 300 MB | Voices vary; public-domain options | High |
| Piper VITS high | 28 M | 32 to 33 MB | Better | 0.12 to 0.43 RTF | 270 MB | Voices vary | High |
| Paradee-8M v1.3 | 7.9 M | 8.5 MB | Near Kokoro | Estimated 0.1 to 0.5 RTF | Estimated 100 to 250 MB | Apache 2.0 | Low, new |
| Kokoro-82M | 82 M | 82 to 140 MB int8 | Best | 1.1 to 3.5 RTF | 500 to 900 MB | Apache 2.0 | High |
| Matcha | ~18 M | 50 to 100 MB | Good | 0.135 RTF | Moderate | Apache 2.0 | Medium |
| KittenTTS nano/mini | 14 to 80 M | 25 to 80 MB | Fair | 0.39 RTF | 320 MB | Check model card | Low |
| Supertonic 3 | 99 M | ~400 MB | Good | 0.79 RTF median | 460 MB+ | OpenRAIL-M | Archived |
| Picovoice Orca | n/a | ~8 MB per voice | Very good | Very fast | 41 MB | Apache code, commercial key | High |
| Cloud (ElevenLabs, Azure, Edge) | n/a | 0 MB | Best | Network bound | Small | Paid or terms | High |

## The decisive evidence

### Kokoro is not a default phone engine

Two independent production datasets agree. Kokoro on Android is slower than real
time on CPU. The 8 GB Galaxy S10 test measured RTF 1.13 for the fp32 English
model and 2.42 for the int8 multilingual model. A production reader app with 63
Android installs measured a median of 3.48.

Kokoro also needs about 500 to 900 MB of process memory on Android. That is a
large fraction of a 4 GB phone and a risk for low-end devices.

Kokoro remains excellent on iOS Metal and on flagship NPUs. It is not a safe
default for Burrow.

### Paradee is the quality-per-byte winner

Paradee is an 8M-parameter distillation of Kokoro. It keeps Kokoro's
architecture at narrower widths.

| Metric | Kokoro | Paradee |
|---|---|---|
| Parameters | 81.8 M | 7.88 M |
| int8 ONNX file | 82 to 92 MB | 8.5 MB |
| Speed, one CPU thread, M4 Pro | 7.6x real time | 62x real time |
| UTMOS, af_heart | 4.52 | 4.38 to 4.40 |
| WER, af_heart | 3.0% | 2.7% on v1.3 eval |
| Voices | 54 | 4 English, 8 across 4 languages |
| License | Apache 2.0 | Apache 2.0 |

v1.3 speaks four English voices (`af_heart`, `bf_isabella`, `am_puck`,
`bm_fable`) plus Hindi, French, and Spanish voices. It is one 8.5 MB ONNX graph
that takes phoneme ids, speed, and a voice index, and returns 24 kHz audio.

The model has no Android benchmark yet. The 62x figure is one Apple M4 Pro
thread. Even if a mid-range phone is eight times slower, the RTF is about 0.13.
A worst case of thirty times slower still gives about 0.48. The spike in phase 0
must confirm this.

### Piper is the safe fallback

Piper VITS is mature, fast, and small. The medium model is 16M parameters,
20 MB in int8, and runs at 0.08 to 0.25 RTF on Android. The high model is 28M
parameters, 33 MB in int8, and runs at 0.12 to 0.43 RTF.

Naturalness is a step below Kokoro and Paradee. UTMOS for the Lessac medium voice
is about 4.36 in the Paradee paper, which is close, but listeners often describe
Piper as flatter and more synthetic. It is a good fallback and a good first ship,
not the best final voice.

Piper voice licensing needs care. The engine is GPL-3.0, but Burrow would use the
VITS ONNX model through sherpa-onnx 2.0, which is Apache 2.0 and does not ship
Piper's engine. Voice licenses vary per file. Safe English options include:

- `en_US-ljspeech-medium` and `en_US-ljspeech-high`: public domain.
- `en_GB-cori-high`: public domain.
- `en_US-kristin-medium`: public domain.
- `en_US-norman-medium`: public domain.
- `en_US-john-medium`: public domain.

Avoid Lessac-derived and Ryan-derived voices. Their training corpus is restricted
to research. Check the `MODEL_CARD` next to each voice. Some voices were retrained
in late 2026, so an old copy with the same name may not qualify.

### Supertonic is not a fit

Supertonic 3 is 99M parameters, about 400 MB of assets, and licensed under
OpenRAIL-M with use restrictions and an attribution requirement. It covers 31
languages, but development ended in 2026. Its Android median RTF is 0.79 with a
p90 of 2.51, so it is not reliably real time. Too large, too conditional, and not
maintained.

### Picovoice Orca is fast and small but not offline in practice

Orca is 8 MB per voice, fast, and natural. The source is Apache 2.0, but the
README requires a secret Picovoice AccessKey tied to an account with usage
limits, and says the key is validated over the internet even though synthesis
runs locally. A key bundled in an APK can be extracted. That breaks the
local-first, no-account guardrail.

### The G2P problem is the real work

sherpa-onnx 2.0.0 removed eSpeak NG to become GPL-free. The cost is that the
English Kokoro frontend now uses a lexicon only. Words not in the lexicon are
dropped. The reported example is "The budget is 1969 dollars" being spoken as
"The budget is dollars", and unknown names disappearing. The Piper VITS path
uses a lexicon too, with improvements for punctuation and split OOV pieces, but
it still has no general fallback for unknown words.

Paradee has the same requirement. It takes phoneme ids, not text, and expects
phonemes written the way Kokoro's misaki frontend writes them.

This means every neural option needs a text frontend:

1. Normalize numbers, currency, percentages, dates, times, ordinals, and common
   abbreviations.
2. Tokenize and tag the text.
3. Look up pronunciations in a dictionary.
4. Fall back to a neural G2P for out-of-vocabulary words.
5. Map phonemes to the model's token ids.

Good GPL-free building blocks exist:

- `misaki-rs` is an MIT Rust port of misaki, the Kokoro frontend. It handles
  numbers, US and UK English, part-of-speech tagging, and dictionary lookup.
  It has an optional eSpeak fallback, which can be disabled with
  `default-features = false`.
- The PeterReid `graphemes_to_phonemes_en_us` ONNX models are Apache 2.0, about
  6 MB, and can serve as the OOV fallback.
- `misaki` itself is Apache 2.0.
- CMUdict is a permissive pronunciation dictionary.

Burrow already has a Rust engine built with `cargo-ndk`. The frontend belongs
there. That keeps it fast, testable, and shared between Piper and Paradee.

## Recommendation

### Primary: Paradee-8M v1.3

Why:

- 8.5 MB, so it can be downloaded on demand in seconds or bundled if needed.
- Kokoro-level naturalness at about one tenth the size.
- Fast enough that a sentence is generated before the previous one finishes.
- Apache 2.0, with no account, no key, and no network at runtime.
- Four English voices cover US/UK and male/female.
- The ONNX graph is simple, which reduces integration risk.

Risks:

- The model is new, released in September and October 2026, with one maintainer.
- No Android benchmark exists yet.
- It needs the G2P frontend.
- The non-English voices need eSpeak NG through misaki, which is GPL. Ship
  English only first, or build a per-language G2P before adding the others.

### Fallback: Piper VITS medium

Why:

- Proven on Android at real-time speeds.
- Small and low memory.
- Public-domain English voices exist.
- It is a good safety net for devices where Paradee misses the speed target.

Ship one or two public-domain voices, not a large catalogue.

### Final fallback: Android system TTS

Keep the current engine. Use it when:

- No neural model is downloaded.
- The device fails the speed or memory check.
- The book language has no supported neural voice.
- The neural engine fails to load.

This keeps read-aloud working on every device, which is the current guarantee.

### Do not make Kokoro the default

Kokoro is the best voice, but on CPU Android it is slower than real time and
memory heavy. It can return later as an optional high-quality voice for devices
that pass a benchmark, or on flagship NPUs through QNN. It should not be the
baseline.

### Do not use cloud voices for the core feature

Cloud voices break the offline and no-account guardrails. If Burrow ever adds a
premium voice, make it opt-in, clearly networked, and never the default.

## Proposed architecture

```
Reader (Dart)
  sentence queue, highlight, settings
        |
        v  MethodChannel
ReadAloudService (Kotlin)
  media session, audio focus, notification, AudioTrack
        |
        +--> Neural engine
        |      Rust frontend: normalize + G2P + token ids
        |      ONNX Runtime: Paradee or Piper
        |
        +--> Android TextToSpeech fallback
```

Key decisions:

- Keep the Dart queue and the `ReadAloudEngine` interface.
- Run synthesis and playback in the foreground service, not in the Dart isolate.
  This preserves screen-off playback and avoids Flutter background limits.
- Put text normalization and G2P in Rust. Expose a small JNI function to Kotlin,
  for example `phonemize(text, dialect) -> int[]`.
- Use ONNX Runtime Android for Paradee. Use the sherpa-onnx AAR or ONNX Runtime
  for Piper.
- Play 24 kHz mono PCM through `AudioTrack`. Keep the existing audio focus and
  media session.
- Synthesize one sentence ahead. Paradee is fast enough that a small buffer hides
  the first-audio delay.
- Split sentences longer than 512 phoneme ids at a word boundary before inference.
- Map the existing rate setting to Paradee's `speed` input. Paradee has no pitch
  input. Hide pitch for neural voices or add a pitch shifter later. Do not fake it
  by resampling, because that also changes speed.
- Report completion per sentence. The current highlight needs no change.
- Download models on demand into app storage, verify SHA-256, support resume and
  delete, and keep a versioned manifest. Do not put a 100 MB model in the base
  APK.
- Run a short first-use benchmark. If RTF is above about 0.8, switch to Piper. If
  that also fails, use system TTS. Tell the user which voice is active.

## Phased plan

### Phase 0: device spike

Build a small Android harness that:

- Loads Paradee int8.
- Runs the misaki-rs frontend on a chapter sample.
- Measures RTF, first-audio latency, peak memory, and battery or thermal drift on
  a low-end, a mid-range, and a flagship phone.
- Repeats with Piper medium on the same devices.

Decision gate: if Paradee holds RTF below 0.5 and memory below 300 MB on the
mid-range device, go Paradee. Otherwise, ship Piper first.

Effort: 1 to 2 days.

### Phase 1: text frontend

- Add `misaki-rs` to the Rust crate without the eSpeak feature.
- Add number, currency, date, and abbreviation normalization.
- Add the optional neural OOV fallback.
- Map phonemes to Paradee token ids.
- Add tests for names, numbers, punctuation, and long sentences.

Effort: 1 to 2 weeks.

### Phase 2: neural engine in the service

- Add ONNX Runtime Android.
- Add model download, checksum, and storage.
- Replace the speech call inside `ReadAloudService` with neural synthesis and
  `AudioTrack`.
- Keep media session, audio focus, notification, skip, and completion events.
- Add the Piper and system TTS fallback chain.
- Add device gating and a first-use benchmark.

Effort: 1 to 2 weeks.

### Phase 3: UX and polish

- Voice picker with short previews.
- Download and storage screen.
- Clear labels: "Neural voice", "System voice", "Downloading", "Not supported
  on this device".
- Empty, error, and offline states.
- Accessibility labels.

Effort: about 1 week.

Total: about 4 to 6 weeks for one developer, plus device testing. Shipping Piper
first can cut roughly 1 to 2 weeks from the first release.

## Risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Paradee is too slow on low-end phones | Medium | High | Phase 0 spike; Piper fallback; device gating |
| Paradee model is abandoned | Medium | Medium | Pin and mirror the 8.5 MB model; Apache 2.0 allows a fork |
| G2P drops names or misreads numbers | High | Medium | Normalization, neural fallback, user pronunciation overrides |
| GPL contamination from eSpeak or piper-phonemize | Medium | High | sherpa-onnx 2.0, misaki-rs without eSpeak, audit the final `.so` |
| Piper voice license is wrong | Medium | High | Use public-domain voices; keep `MODEL_CARD`; legal review |
| Memory or thermal problems | Medium | Medium | Release the session when idle; buffer only one sentence; fallback |
| Background playback stalls | Low | High | Synthesize in the service, not in Dart |
| Pitch setting disappears | High | Low | Hide pitch for neural voices or add a pitch shifter |
| APK grows too large | Low | Medium | On-demand download, not bundled |
| Android 16 KB page size | Low | Medium | Use recent sherpa-onnx or ONNX Runtime; test on Android 15+ |

## Decision matrix

Scores are 1 to 5, higher is better. No total is shown because the weights depend
on whether the first release values quality or schedule more. The per-criterion
scores make that tradeoff visible.

| Option | Offline | Naturalness | Size | Speed | Memory | License | Effort |
|---|---|---|---|---|---|---|---|
| Paradee | 5 | 4.5 | 5 | 5 | 4 | 5 | 2.5 |
| Piper medium | 5 | 3.5 | 4.5 | 5 | 4 | 4 | 4.5 |
| Kokoro | 5 | 5 | 2 | 1.5 | 2 | 5 | 4 |
| Supertonic | 5 | 4 | 1.5 | 3 | 2.5 | 3 | 3 |
| Orca | 2 | 4.5 | 5 | 5 | 5 | 1.5 | 4 |
| System TTS | 5 | 2.5 | 5 | 5 | 5 | 5 | 5 |

Paradee wins on quality and size. Piper wins on maturity and effort. That is why
the proposal is Paradee as the target and Piper as the fallback, with the phase 0
spike as the tiebreaker.

## Open questions

1. Which target devices must hold real time? A Pixel 6a-class phone is a good
   minimum bar.
2. Is a 4 to 6 week effort acceptable, or should the first release ship Piper in
   1 to 2 weeks?
3. Is pitch control a must-have? If yes, budget for a pitch shifter.
4. Should non-English voices ship later? That adds per-language G2P work and
   brings the eSpeak GPL question back.
5. Where will models be hosted? Burrow has no server today. GitHub Releases works
   for a small model if bandwidth is acceptable; otherwise use object storage.
6. Is a legal review available? The voice and G2P licenses are the highest
   non-technical risk.

## Sources

- sherpa-onnx 2.0.0 release and PR 4055, removal of eSpeak NG.
- sherpa-onnx issue 4139, Kokoro lexicon frontend drops numbers and OOV words.
- sherpa-onnx issue 4002, eSpeak removal confirmation.
- sherpa-onnx Kotlin TTS API and Android AAR releases.
- `k2-fsa/sherpa-onnx` Flutter package, version 2.0.1.
- Kokoro-82M model card and VOICES.md.
- Paradee-8M v1.2 and v1.3 model cards.
- Paradee paper, arXiv 2610.06817.
- misaki and misaki-rs.
- PeterReid graphemes_to_phonemes ONNX models.
- Piper voice licensing and `COMMERCIAL_USE.md`.
- Éist on-device TTS benchmark, September 2026.
- VoicePing offline TTS benchmark, February 2026.
- Sage S24 Ultra Kokoro QNN report.
- Picovoice Orca README, AccessKey section.
- Supertonic 3 model card and license.
