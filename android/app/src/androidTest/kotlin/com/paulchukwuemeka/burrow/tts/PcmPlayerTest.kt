package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class PcmPlayerTest {
    @Before
    fun loadFrontend() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        EnginePackManager.get(context).ensureReady { _, _ -> }
        TtsFrontend.initialize(context)
    }

    @Test
    fun plays_synthesized_audio_to_the_end() {
        val modelPath = InstrumentationRegistry.getArguments()
            .getString("paradeeModel") ?: "/data/local/tmp/paradee_int8.onnx"
        val chunk = TtsFrontend.phonemize("Hello.", false).first()
        val samples = ParadeeEngine(modelPath).use { it.synthesize(chunk, voice = 0, speed = 1.0f) }
        assertTrue(samples.isNotEmpty())

        val done = CountDownLatch(1)
        PcmPlayer(ParadeeEngine.SAMPLE_RATE).use { player ->
            player.play(samples) { done.countDown() }
            assertTrue("playback did not finish", done.await(30, TimeUnit.SECONDS))
        }
    }
}
