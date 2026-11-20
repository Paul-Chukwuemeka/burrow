package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TtsFrontendTest {
    @Before
    fun loadFrontend() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        EnginePackManager.get(context).ensureReady { _, _ -> }
        TtsFrontend.initialize(context)
    }

    @Test
    fun phonemize_returns_chunks() {
        val chunks = TtsFrontend.phonemize("Hello, world!", false)
        assertTrue(chunks.isNotEmpty())
        assertTrue(chunks.all { it.isNotEmpty() })
    }
}
