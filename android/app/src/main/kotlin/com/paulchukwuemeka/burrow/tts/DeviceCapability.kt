package com.paulchukwuemeka.burrow.tts

enum class EngineKind { PARADEE, PIPER, SYSTEM }

/**
 * Picks the first neural engine worth trying on this phone.
 *
 * Paradee needs arm64 and at least 3 GB of RAM. Once a real-time factor has
 * been measured it must also stay at 0.8 or lower. A phone below those limits
 * uses the smaller Piper voice; the service drops to system TTS if that voice
 * is missing too.
 */
fun chooseEngine(totalRamMb: Long, abi: String, measuredRtf: Double?): EngineKind {
    val canRunParadee = abi == "arm64-v8a" && totalRamMb >= 3_072
    if (!canRunParadee) return EngineKind.PIPER
    if (measuredRtf != null && measuredRtf > 0.8) return EngineKind.PIPER
    return EngineKind.PARADEE
}

/** Real-time factor: wall seconds divided by audio seconds. Lower is faster. */
fun realTimeFactor(elapsedMs: Long, audioSeconds: Float): Double? =
    if (audioSeconds <= 0f) null else elapsedMs / 1000.0 / audioSeconds
