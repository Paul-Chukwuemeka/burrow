# Text-to-speech device spike

This spike measures the two offline neural voices before Burrow fixes its
engine choice. The decision rule lives in the main plan: use Paradee when the
mid-range device holds a real-time factor of 0.5 or lower and peak memory of
300 MB or lower; otherwise make Piper the primary engine.

## Devices

| Role | Device | SoC | RAM | Android | On battery? |
| --- | --- | --- | --- | --- | --- |
| Low | to be filled | | | | |
| Mid | to be filled | | | | |
| Flagship | to be filled | | | | |
| Emulator (not gating) | Medium Phone API 36.1 (AVD) | x86_64 host | 2048 MB | 16 | no |

Only an emulator is available here, so the rows above stay open until the app
is run on three physical phones. Emulator numbers are recorded for reference;
they cannot settle the gate because x86_64 emulation does not predict phone
performance. The emulator run measured 88 sentences at about 2,000 words:
Paradee reached RTF 0.049 with 301 ms first audio and 560 MB peak native heap;
Piper reached RTF 0.405 with 2431 ms first audio and 568 MB peak native heap.
Both peaks include the ONNX Runtime already loaded for the other run, so they
do not isolate an engine's own memory cost.

## Models

- Paradee: `paradee_int8.onnx` from
  `sahilmahendrakar/Paradee-8M-v1.3`, 8,462,503 bytes.
- Piper: `vits-piper-en_US-ljspeech-medium-int8.tar.bz2` from the sherpa-onnx
  `tts-models` release; the harness uses `en_US-ljspeech-medium.onnx` and
  `tokens.txt`.

Push both to the device before the run:

```bash
adb push paradee_int8.onnx /data/local/tmp/paradee_int8.onnx
adb shell mkdir -p /data/local/tmp/piper-ljspeech-medium
adb push en_US-ljspeech-medium.onnx /data/local/tmp/piper-ljspeech-medium/
adb push tokens.txt /data/local/tmp/piper-ljspeech-medium/
```

## Text sample

`TtsSpikeTest` repeats one public-domain-style paragraph 20 times, for about
2,000 words. The same text is used for both engines and every device, so the
audio seconds are comparable.

## Metrics

The test logs one line per engine with:

- **Warm RTF**: wall seconds / audio seconds, after a one-sentence warm-up.
- **First-audio latency**: milliseconds from the first synthesis call to its
  samples, including the first native graph run.
- **Peak native memory**: maximum native heap increase above the baseline, in
  MB, sampled after each sentence.
- **Thermal status**: Android's thermal status at the end of the run.

Run the harness from `android/`:

```bash
./gradlew :app:connectedDebugAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.class=com.paulchukwuemeka.burrow.tts.TtsSpikeTest
```

Copy the lines tagged `TtsSpike` from logcat into the table below.

## Results

| Device | Engine | Warm RTF | First audio (ms) | Peak memory (MB) | Thermal |
| --- | --- | ---: | ---: | ---: | --- |
| Emulator | Paradee | 0.049 | 301 | 560 | 0 |
| Emulator | Piper | 0.405 | 2431 | 568 | 0 |
| Low | Paradee | | | | |
| Low | Piper | | | | |
| Mid | Paradee | | | | |
| Mid | Piper | | | | |
| Flagship | Paradee | | | | |
| Flagship | Piper | | | | |

## Gate

The gate stays open until the low, mid and flagship rows are filled. Until
then Paradee is the primary engine with Piper as the fallback, which is safe:
a device that cannot keep up falls back on the first measured utterance.
