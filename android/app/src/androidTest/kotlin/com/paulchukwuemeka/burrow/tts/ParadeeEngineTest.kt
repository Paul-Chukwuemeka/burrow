package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ParadeeEngineTest {
    @Before
    fun loadFrontend() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        EnginePackManager.get(context).ensureReady { _, _ -> }
        TtsFrontend.initialize(context)
    }

    @Test
    fun synthesizes_audio_with_the_paradee_voice() {
        val modelPath = InstrumentationRegistry.getArguments()
            .getString("paradeeModel") ?: "/data/local/tmp/paradee_int8.onnx"
        val chunk = TtsFrontend.phonemize("Hello, world!", false).first()
        ParadeeEngine(modelPath).use { engine ->
            val samples = engine.synthesize(chunk, voice = 0, speed = 1.0f)
            assertTrue(samples.isNotEmpty())
        }
    }
}
