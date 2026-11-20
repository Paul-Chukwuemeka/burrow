package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EngineSelectionTest {
    @Test
    fun falls_back_to_system_when_the_model_is_missing() {
        val chain = EngineChain(paradeeAvailable = false, piperAvailable = false)
        assertEquals(EngineKind.SYSTEM, chain.start())
    }

    @Test
    fun starts_with_paradee_when_it_is_ready() {
        val chain = EngineChain(paradeeAvailable = true, piperAvailable = true)
        assertEquals(EngineKind.PARADEE, chain.start())
    }

    @Test
    fun walks_the_chain_to_piper_then_system() {
        val chain = EngineChain(paradeeAvailable = true, piperAvailable = true)
        assertEquals(EngineKind.PIPER, chain.next(EngineKind.PARADEE))
        assertEquals(EngineKind.SYSTEM, chain.next(EngineKind.PIPER))
        assertNull(chain.next(EngineKind.SYSTEM))
    }

    @Test
    fun skips_paradee_when_its_model_is_missing() {
        val chain = EngineChain(paradeeAvailable = false, piperAvailable = true)
        assertEquals(EngineKind.PIPER, chain.start())
        assertEquals(EngineKind.SYSTEM, chain.next(EngineKind.PIPER))
    }
}
