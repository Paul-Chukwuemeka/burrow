package com.paulchukwuemeka.burrow.tts

/**
 * Inputs for the Paradee ONNX graph. The token ids get one 0 pad at each end
 * and are capped at [MAX_TOKENS] including the pads, as the model expects.
 */
class ParadeeInputs private constructor(
    val ids: LongArray,
    val voice: LongArray,
    val speed: FloatArray,
) {
    companion object {
        const val MAX_TOKENS = 512

        fun build(tokenIds: IntArray, voice: Int, speed: Float): ParadeeInputs {
            val count = minOf(tokenIds.size, MAX_TOKENS - 2)
            val ids = LongArray(count + 2)
            for (index in 0 until count) {
                ids[index + 1] = tokenIds[index].toLong()
            }
            return ParadeeInputs(
                ids = ids,
                voice = longArrayOf(voice.toLong()),
                speed = floatArrayOf(speed),
            )
        }
    }
}
