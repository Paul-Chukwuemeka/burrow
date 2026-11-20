package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class NeuralSpeechTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val root = File(context.filesDir, "tts-test")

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
    fun speaks_a_sentence_with_paradee() {
        val done = CountDownLatch(1)
        val errors = mutableListOf<String>()
        val speech = NeuralSpeech(
            context = context,
            rootDir = root,
            onDone = { done.countDown() },
            onError = { errors.add(it) },
            onEngineChanged = {},
        )
        speech.use {
            it.speak("Hello, world!", "paradee-1", EngineKind.PARADEE, "neural:af_heart", 1f)
            assertTrue("errors: $errors", done.await(90, TimeUnit.SECONDS))
            assertEquals(EngineKind.PARADEE, it.activeEngine)
        }
    }

    @Test
    fun falls_back_to_piper_when_paradee_is_not_downloaded() {
        val done = CountDownLatch(1)
        val changes = mutableListOf<EngineKind>()
        val speech = NeuralSpeech(
            context = context,
            rootDir = root,
            onDone = { done.countDown() },
            onError = {},
            onEngineChanged = { changes.add(it) },
        )
        speech.use {
            it.speak("Hello.", "piper-1", EngineKind.PIPER, null, 1f)
            assertTrue(done.await(90, TimeUnit.SECONDS))
            assertEquals(EngineKind.PIPER, it.activeEngine)
        }
    }
}
