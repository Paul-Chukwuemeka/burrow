package com.paulchukwuemeka.burrow.tts

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class EnginePackInstrumentedTest {
    @Test
    fun downloads_verifies_and_loads_the_pack() {
        val manager = EnginePackManager.get(
            InstrumentationRegistry.getInstrumentation().targetContext,
        )
        assertTrue("engine pack did not download", manager.ensureReady { _, _ -> })
        assertTrue(manager.isReady())
        assertEquals(3, manager.paths().size)
        manager.loadAll()
    }
}
