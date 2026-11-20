package com.paulchukwuemeka.burrow.tts

/** One downloadable model: where it lives and what it must hash to. */
data class ModelSpec(
    val dirName: String,
    val fileName: String,
    val url: String,
    val sizeBytes: Long,
    val sha256: String,
)

/** Pinned facts about the Paradee-8M v1.3 release. */
object ParadeeManifest {
    const val DIR_NAME = "paradee-8m-v1.3"
    const val FILE_NAME = "paradee_int8.onnx"
    const val URL =
        "https://huggingface.co/sahilmahendrakar/Paradee-8M-v1.3/resolve/main/onnx/paradee_int8.onnx"
    const val SIZE_BYTES = 8_462_503L
    const val SHA256 = "f68ed87562d040693dd0dd34e99c11b35ca24294e2149b840503bd1f25a2199f"
    const val SAMPLE_RATE = 24000

    val SPEC = ModelSpec(DIR_NAME, FILE_NAME, URL, SIZE_BYTES, SHA256)

    /** A voice: the id suffix, the model's voice position, and a UI label. */
    data class Voice(val id: String, val label: String, val position: Int)

    val VOICES = listOf(
        Voice("af_heart", "Heart, US female", 0),
        Voice("bf_isabella", "Isabella, British female", 1),
        Voice("am_puck", "Puck, US male", 2),
        Voice("bm_fable", "Fable, British male", 3),
        Voice("hf_alpha", "Alpha, Hindi female", 4),
        Voice("hm_omega", "Omega, Hindi male", 5),
        Voice("ff_siwis", "Siwis, French female", 6),
        Voice("em_alex", "Alex, Spanish male", 7),
    )

    /** Language dictionary the frontend should use for a voice. */
    fun isBritish(voiceId: String): Boolean =
        voiceId.endsWith("bf_isabella") || voiceId.endsWith("bm_fable")
}
