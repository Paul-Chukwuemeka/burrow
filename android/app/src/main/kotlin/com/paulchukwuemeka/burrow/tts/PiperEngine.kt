package com.paulchukwuemeka.burrow.tts

import com.k2fsa.sherpa.onnx.GenerationConfig
import com.k2fsa.sherpa.onnx.OfflineTts
import com.k2fsa.sherpa.onnx.OfflineTtsConfig
import com.k2fsa.sherpa.onnx.OfflineTtsModelConfig
import com.k2fsa.sherpa.onnx.OfflineTtsVitsModelConfig
import java.io.Closeable
import java.io.File

/**
 * Runs a Piper VITS voice through sherpa-onnx.
 *
 * sherpa-onnx 2.0 no longer bundles an espeak-ng phonemizer, so the phonemes
 * come from our own Rust frontend and are passed as codepoints. That keeps
 * every shipped library free of GPL code.
 */
class PiperEngine(modelDir: String, threads: Int = 2) : Closeable {
    private val tts: OfflineTts

    val sampleRate: Int

    init {
        val dir = File(modelDir)
        val model = File(dir, MODEL_FILE)
        val tokens = File(dir, TOKENS_FILE)
        require(model.isFile) { "missing Piper model: $model" }
        require(tokens.isFile) { "missing Piper tokens: $tokens" }
        val config = OfflineTtsConfig(
            model = OfflineTtsModelConfig(
                vits = OfflineTtsVitsModelConfig(
                    model = model.absolutePath,
                    tokens = tokens.absolutePath,
                ),
                numThreads = threads,
            ),
        )
        tts = OfflineTts(config = config)
        sampleRate = tts.sampleRate()
    }

    fun synthesize(text: String, speed: Float): FloatArray {
        val sentences = TtsFrontend.piperPhonemes(text, british = false)
        if (sentences.isEmpty()) return FloatArray(0)
        val config = GenerationConfig().apply {
            this.speed = speed
            sid = 0
            phonemeCodepoints = sentences
        }
        return tts.generateWithConfig("", config).samples
    }

    override fun close() {
        tts.release()
    }

    companion object {
        const val MODEL_FILE = "en_US-ljspeech-medium.onnx"
        const val TOKENS_FILE = "tokens.txt"
    }
}
