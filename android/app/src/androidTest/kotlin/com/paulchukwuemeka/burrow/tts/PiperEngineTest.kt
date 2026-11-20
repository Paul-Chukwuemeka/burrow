package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PiperEngineTest {
    @Test
    fun piper_synthesizes_audio() {
        PiperEngine(piperVoiceDir()).use { engine ->
            val samples = engine.synthesize("Hello.", speed = 1.0f)
            assertTrue(samples.isNotEmpty())
        }
    }

    private fun piperVoiceDir(): String =
        InstrumentationRegistry.getArguments().getString("piperVoiceDir")
            ?: "/data/local/tmp/piper-ljspeech-medium"
}
