package com.paulchukwuemeka.burrow.tts

/** The ordered neural engines, with system TTS as the last resort. */
class EngineChain(
    private val paradeeAvailable: Boolean,
    private val piperAvailable: Boolean,
) {
    fun start(): EngineKind = when {
        paradeeAvailable -> EngineKind.PARADEE
        piperAvailable -> EngineKind.PIPER
        else -> EngineKind.SYSTEM
    }

    fun next(current: EngineKind): EngineKind? = when (current) {
        EngineKind.PARADEE -> if (piperAvailable) EngineKind.PIPER else EngineKind.SYSTEM
        EngineKind.PIPER -> EngineKind.SYSTEM
        EngineKind.SYSTEM -> null
    }
}
