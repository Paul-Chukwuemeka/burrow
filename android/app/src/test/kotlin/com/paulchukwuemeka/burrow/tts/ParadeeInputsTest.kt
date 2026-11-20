package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class ParadeeInputsTest {
    @Test
    fun pads_and_caps_the_token_ids() {
        val input = ParadeeInputs.build(IntArray(600) { 1 }, voice = 0, speed = 1.0f)
        assertEquals(512, input.ids.size)
        assertEquals(0L, input.ids.first())
        assertEquals(0L, input.ids.last())
    }

    @Test
    fun keeps_short_inputs_with_both_pads() {
        val input = ParadeeInputs.build(intArrayOf(5, 6), voice = 2, speed = 0.9f)
        assertArrayEquals(longArrayOf(0, 5, 6, 0), input.ids)
        assertArrayEquals(longArrayOf(2), input.voice)
        assertArrayEquals(floatArrayOf(0.9f), input.speed, 0.0f)
    }
}
