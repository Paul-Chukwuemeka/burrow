package com.paulchukwuemeka.burrow.tts

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.nio.FloatBuffer
import java.nio.LongBuffer

/** Runs the Paradee-8M ONNX graph: phoneme ids in, 24 kHz mono audio out. */
class ParadeeEngine(modelPath: String, threads: Int = 4) : Closeable {
    private val environment = OrtEnvironment.getEnvironment()
    private val session: OrtSession

    val sampleRate: Int = SAMPLE_RATE

    init {
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(threads)
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
        }
        session = environment.createSession(modelPath, options)
    }

    fun synthesize(tokenIds: IntArray, voice: Int, speed: Float): FloatArray {
        val input = ParadeeInputs.build(tokenIds, voice, speed)
        return OnnxTensor.createTensor(
            environment,
            LongBuffer.wrap(input.ids),
            longArrayOf(1, input.ids.size.toLong()),
        ).use { ids ->
            OnnxTensor.createTensor(
                environment,
                LongBuffer.wrap(input.voice),
                longArrayOf(1),
            ).use { voiceTensor ->
                OnnxTensor.createTensor(
                    environment,
                    FloatBuffer.wrap(input.speed),
                    longArrayOf(1),
                ).use { speedTensor ->
                    val inputs = mapOf(
                        "input_ids" to ids,
                        "voice" to voiceTensor,
                        "speed" to speedTensor,
                    )
                    session.run(inputs).use { output ->
                        val waveform = output.get(0) as OnnxTensor
                        val buffer = waveform.floatBuffer
                        val samples = FloatArray(buffer.remaining())
                        buffer.get(samples)
                        samples
                    }
                }
            }
        }
    }

    override fun close() {
        session.close()
    }

    companion object {
        const val SAMPLE_RATE = 24000
    }
}
