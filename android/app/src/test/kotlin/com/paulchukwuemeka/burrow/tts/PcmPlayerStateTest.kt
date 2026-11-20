package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertEquals
import org.junit.Test

class PcmPlayerStateTest {
    @Test
    fun stop_from_playing_is_idempotent() {
        val state = PcmPlayerState()
        state.start()
        state.stop()
        state.stop()
        assertEquals(PcmPlayerState.Idle, state.current)
    }

    @Test
    fun pause_and_resume_move_between_playing_and_paused() {
        val state = PcmPlayerState()
        state.start()
        state.pause()
        assertEquals(PcmPlayerState.Paused, state.current)
        state.resume()
        assertEquals(PcmPlayerState.Playing, state.current)
    }
}
