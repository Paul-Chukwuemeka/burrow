package com.paulchukwuemeka.burrow.tts

/** Pinned facts about the Piper fallback voice, LJSpeech medium int8. */
object PiperManifest {
    const val VOICE_ID = "piper:ljspeech"
    const val DIR_NAME = "piper-ljspeech-medium"
    const val MODEL_FILE = "en_US-ljspeech-medium.onnx"
    const val TOKENS_FILE = "tokens.txt"

    private const val ARCHIVE_URL =
        "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/" +
            "vits-piper-en_US-ljspeech-medium-int8.tar.bz2"

    val ARCHIVE = ArchiveSpec(
        url = ARCHIVE_URL,
        sizeBytes = 21_090_429L,
        sha256 = "24dc3bd77dd48c291e52c297878d3437c9492f245d823d7f6a06c4bbb67f4b6b",
    )

    val SPEC = ModelSpec(
        dirName = DIR_NAME,
        files = listOf(
            ModelFile(
                name = MODEL_FILE,
                sizeBytes = 19_349_795L,
                sha256 = "206a8403baad4df7642156918a6ebe205798290d82f24d0d0119d7afa8a2738e",
            ),
            ModelFile(
                name = TOKENS_FILE,
                sizeBytes = 940L,
                sha256 = "ef3a7e4a8d1af0c9d4dc45aaae1a6242ebe24a7ed6f3d025a49eb29682784c6d",
            ),
        ),
        archive = ARCHIVE,
    )
}
