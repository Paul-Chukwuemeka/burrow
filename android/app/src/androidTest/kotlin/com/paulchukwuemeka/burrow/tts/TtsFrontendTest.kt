package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TtsFrontendTest {
    @Test
    fun phonemize_returns_chunks() {
        val chunks = TtsFrontend.phonemize("Hello, world!", false)
        assertTrue(chunks.isNotEmpty())
        assertTrue(chunks.all { it.isNotEmpty() })
    }
}
