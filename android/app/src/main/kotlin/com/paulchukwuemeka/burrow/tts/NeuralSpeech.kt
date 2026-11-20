package com.paulchukwuemeka.burrow.tts

import android.app.ActivityManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.util.Log
import java.io.Closeable
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Synthesizes and plays one sentence at a time, outside the service's main
 * thread. Neural engines are tried in order; system TTS stays in the service.
 */
class NeuralSpeech(
    private val context: Context,
    private val rootDir: File = File(context.filesDir, "tts"),
    private val prefs: SharedPreferences = context.getSharedPreferences(
        "burrow_read_aloud",
        Context.MODE_PRIVATE,
    ),
    private val onDone: (String) -> Unit,
    private val onError: (String) -> Unit,
    private val onEngineChanged: (EngineKind) -> Unit,
) : Closeable {
    private val executor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "burrow-neural-tts")
    }
    private val manager = TtsModelManager(rootDir, HttpDownloader())

    @Volatile
    private var cancelled = false

    @Volatile
    private var generation = 0

    @Volatile
    private var player: PcmPlayer? = null

    @Volatile
    var activeEngine: EngineKind = EngineKind.SYSTEM
        private set

    fun speak(
        text: String,
        utteranceId: String,
        requested: EngineKind?,
        voiceId: String?,
        rate: Float,
    ) {
        stop()
        val token = ++generation
        executor.execute {
            if (token != generation) return@execute
            cancelled = false
            val storedRtf = prefs.getFloat(KEY_RTF, -1f)
            val measured = if (storedRtf >= 0f) storedRtf.toDouble() else null
            val preferred = requested ?: chooseEngine(totalRamMb(), abi(), measured)
            val voice = voiceId ?: "neural:${ParadeeManifest.VOICES.first().id}"
            val paradeeReady = manager.status(voice) == ModelStatus.Downloaded
            val piperReady = manager.status(PiperManifest.VOICE_ID) == ModelStatus.Downloaded
            val chain = EngineChain(paradeeReady, piperReady)
            var engine: EngineKind? = when (preferred) {
                EngineKind.PARADEE -> if (paradeeReady) preferred else chain.start()
                EngineKind.PIPER -> if (piperReady) preferred else chain.start()
                EngineKind.SYSTEM -> chain.start()
            }
            while (engine != null && token == generation && !cancelled) {
                activeEngine = engine
                prefs.edit().putString(KEY_ENGINE, engine.name).apply()
                if (engine != preferred) onEngineChanged(engine)
                try {
                    synthesize(engine, text, voice, rate)
                    if (token == generation && !cancelled) {
                        onDone(utteranceId)
                        return@execute
                    }
                } catch (error: Exception) {
                    Log.w(TAG, "engine $engine failed", error)
                    onError(utteranceId)
                }
                val next = chain.next(engine)
                if (next != null) {
                    onEngineChanged(next)
                    engine = next
                } else {
                    engine = null
                }
            }
            if (token == generation && !cancelled) onError(utteranceId)
        }
    }

    private fun synthesize(engine: EngineKind, text: String, voiceId: String, rate: Float) {
        when (engine) {
            EngineKind.PARADEE -> synthesizeParadee(text, voiceId, rate)
            EngineKind.PIPER -> synthesizePiper(text, rate)
            EngineKind.SYSTEM -> error("system TTS is owned by the service")
        }
    }

    private fun synthesizeParadee(text: String, voiceId: String, rate: Float) {
        val chunks = TtsFrontend.phonemize(text, ParadeeManifest.isBritish(voiceId))
        require(chunks.isNotEmpty()) { "no phonemes for the sentence" }
        val model = File(manager.modelDir(voiceId), ParadeeManifest.FILE_NAME)
        val voice = ParadeeManifest.VOICES
            .firstOrNull { "neural:${it.id}" == voiceId }
            ?.position ?: 0
        val started = System.nanoTime()
        var audioSeconds = 0f
        ParadeeEngine(model.absolutePath).use { engine ->
            for (chunk in chunks) {
                val samples = engine.synthesize(chunk, voice, rate)
                audioSeconds += samples.size.toFloat() / engine.sampleRate
                play(samples, engine.sampleRate)
            }
        }
        recordRtf(started, audioSeconds)
    }

    private fun synthesizePiper(text: String, rate: Float) {
        val modelDir = manager.modelDir(PiperManifest.VOICE_ID)
        PiperEngine(modelDir.absolutePath).use { engine ->
            val samples = engine.synthesize(text, rate)
            play(samples, engine.sampleRate)
        }
    }

    private fun play(samples: FloatArray, sampleRate: Int) {
        val done = CountDownLatch(1)
        val current = PcmPlayer(sampleRate)
        player = current
        try {
            current.play(samples) { done.countDown() }
            while (!cancelled && !done.await(100, TimeUnit.MILLISECONDS)) {
                // Wait in short slices so stop() can cancel the utterance.
            }
        } finally {
            if (player === current) player = null
            current.close()
        }
    }

    private fun recordRtf(startedNanos: Long, audioSeconds: Float) {
        if (prefs.contains(KEY_RTF)) return
        val elapsedMs = (System.nanoTime() - startedNanos) / 1_000_000L
        val rtf = realTimeFactor(elapsedMs, audioSeconds) ?: return
        prefs.edit().putFloat(KEY_RTF, rtf.toFloat()).apply()
    }

    private fun totalRamMb(): Long {
        val info = ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager)
            ?.getMemoryInfo(info)
        return info.totalMem / (1024L * 1024L)
    }

    private fun abi(): String = Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"

    fun pause() {
        player?.pause()
    }

    fun resume() {
        player?.resume()
    }

    fun stop() {
        cancelled = true
        generation++
        player?.stop()
        player = null
    }

    override fun close() {
        stop()
        executor.shutdownNow()
    }

    companion object {
        private const val TAG = "NeuralSpeech"
        private const val KEY_RTF = "neural_rtf"
        const val KEY_ENGINE = "active_engine"
    }
}
