package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DeviceCapabilityTest {
    @Test
    fun low_ram_skips_paradee() {
        assertEquals(EngineKind.PIPER, chooseEngine(2048, "arm64-v8a", 0.2))
    }

    @Test
    fun slow_rtf_skips_paradee() {
        assertEquals(EngineKind.PIPER, chooseEngine(6144, "arm64-v8a", 0.9))
    }

    @Test
    fun capable_device_uses_paradee() {
        assertEquals(EngineKind.PARADEE, chooseEngine(6144, "arm64-v8a", 0.3))
    }

    @Test
    fun first_run_tries_paradee_on_capable_hardware() {
        assertEquals(EngineKind.PARADEE, chooseEngine(6144, "arm64-v8a", null))
    }

    @Test
    fun a_32_bit_phone_skips_paradee() {
        assertEquals(EngineKind.PIPER, chooseEngine(6144, "armeabi-v7a", 0.3))
    }

    @Test
    fun rtf_is_elapsed_wall_time_over_audio_seconds() {
        assertEquals(0.25, realTimeFactor(500L, 2f)!!, 0.0001)
        assertNull(realTimeFactor(500L, 0f))
    }
}
