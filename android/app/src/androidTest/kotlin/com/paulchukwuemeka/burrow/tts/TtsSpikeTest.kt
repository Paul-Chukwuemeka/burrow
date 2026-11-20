package com.paulchukwuemeka.burrow.tts

import android.os.Build
import android.os.Debug
import android.os.PowerManager
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class TtsSpikeTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val root = File(context.filesDir, "tts-spike")

    @Before
    fun copyModels() {
        EnginePackManager.get(context).ensureReady { _, _ -> }
        TtsFrontend.initialize(context)
        val paradeeDir = File(root, ParadeeManifest.DIR_NAME).apply { mkdirs() }
        File("/data/local/tmp/paradee_int8.onnx")
            .copyTo(File(paradeeDir, ParadeeManifest.FILE_NAME), overwrite = true)
        val piperDir = File(root, PiperManifest.DIR_NAME).apply { mkdirs() }
        File("/data/local/tmp/piper-ljspeech-medium", PiperManifest.MODEL_FILE)
            .copyTo(File(piperDir, PiperManifest.MODEL_FILE), overwrite = true)
        File("/data/local/tmp/piper-ljspeech-medium", PiperManifest.TOKENS_FILE)
            .copyTo(File(piperDir, PiperManifest.TOKENS_FILE), overwrite = true)
    }

    @Test
    fun measures_both_engines_on_the_fixed_chapter() {
        runEngine(EngineKind.PARADEE, CHAPTER)
        runEngine(EngineKind.PIPER, CHAPTER)
    }

    private fun runEngine(engine: EngineKind, sentences: List<String>) {
        val paradeeModel = File(File(root, ParadeeManifest.DIR_NAME), ParadeeManifest.FILE_NAME)
        val piperDir = File(root, PiperManifest.DIR_NAME)

        // Warm-up: pay the native library and graph setup cost outside the
        // timed run, so the reported RTF describes steady playback.
        when (engine) {
            EngineKind.PARADEE ->
                ParadeeEngine(paradeeModel.absolutePath).use { tts ->
                    val chunk = TtsFrontend.phonemize(sentences.first(), false).first()
                    tts.synthesize(chunk, voice = 0, speed = 1f)
                }
            EngineKind.PIPER ->
                PiperEngine(piperDir.absolutePath).use { tts ->
                    tts.synthesize(sentences.first(), speed = 1f)
                }
            EngineKind.SYSTEM -> return
        }

        val baseline = Debug.getNativeHeapAllocatedSize()
        var peakBytes = 0L
        var frames = 0L
        var rate = 0
        var firstAudioMs = -1L
        val wallStart = System.nanoTime()

        when (engine) {
            EngineKind.PARADEE ->
                ParadeeEngine(paradeeModel.absolutePath).use { tts ->
                    for (sentence in sentences) {
                        val started = System.nanoTime()
                        for (chunk in TtsFrontend.phonemize(sentence, false)) {
                            val samples = tts.synthesize(chunk, voice = 0, speed = 1f)
                            if (firstAudioMs < 0) {
                                firstAudioMs = (System.nanoTime() - started) / 1_000_000L
                            }
                            frames += samples.size
                            rate = tts.sampleRate
                        }
                        peakBytes = maxOf(peakBytes, Debug.getNativeHeapAllocatedSize() - baseline)
                    }
                }
            EngineKind.PIPER ->
                PiperEngine(piperDir.absolutePath).use { tts ->
                    for (sentence in sentences) {
                        val started = System.nanoTime()
                        val samples = tts.synthesize(sentence, speed = 1f)
                        if (firstAudioMs < 0) {
                            firstAudioMs = (System.nanoTime() - started) / 1_000_000L
                        }
                        frames += samples.size
                        rate = tts.sampleRate
                        peakBytes = maxOf(peakBytes, Debug.getNativeHeapAllocatedSize() - baseline)
                    }
                }
            EngineKind.SYSTEM -> return
        }

        val wallMs = (System.nanoTime() - wallStart) / 1_000_000L
        val audioSeconds = frames.toFloat() / rate.coerceAtLeast(1)
        val rtf = realTimeFactor(wallMs, audioSeconds)
        val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            @Suppress("MissingPermission")
            context.getSystemService(PowerManager::class.java)?.currentThermalStatus
        } else {
            null
        }
        Log.i(
            TAG,
            "engine=${engine.name} sentences=${sentences.size} " +
                "warmRtf=$rtf firstAudioMs=$firstAudioMs " +
                "peakNativeMb=${peakBytes / 1_048_576L} thermal=$thermal",
        )
        assertTrue("no audio measured for $engine", rtf != null && rtf > 0)
    }

    companion object {
        private const val TAG = "TtsSpike"
        private val PARAGRAPH = listOf(
            "The morning light fell across the quiet library, and the dust rose slowly in the air as the old clock struck the hour.",
            "Mara opened the book she had carried since childhood, tracing the margin notes with a finger that remembered every line by heart.",
            "Outside, the street was waking: a cart rolled over the stones, a neighbor called a greeting, and somewhere a kettle began to sing.",
            "She read aloud to the empty room, and the words sounded less like a story and more like a promise she had kept for years.",
        )
        val CHAPTER: List<String> = List(22) { PARAGRAPH }.flatten()
    }
}
