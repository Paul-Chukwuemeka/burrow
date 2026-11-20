package com.paulchukwuemeka.burrow.tts

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.SystemClock
import java.io.Closeable

/** Pure playback states, kept apart so the JVM tests can drive them. */
class PcmPlayerState {
    enum class Phase { Idle, Playing, Paused }

    @Volatile
    var current: Phase = Phase.Idle
        private set

    fun start() {
        current = Phase.Playing
    }

    fun pause() {
        if (current == Phase.Playing) current = Phase.Paused
    }

    fun resume() {
        if (current == Phase.Paused) current = Phase.Playing
    }

    fun stop() {
        current = Phase.Idle
    }

    companion object {
        val Idle = Phase.Idle
        val Playing = Phase.Playing
        val Paused = Phase.Paused
    }
}

/**
 * Plays mono float samples with [AudioTrack]. The caller owns audio focus and
 * volume; this class only streams, pauses, resumes and reports completion.
 */
class PcmPlayer(private val sampleRate: Int) : Closeable {
    private val state = PcmPlayerState()
    private val lock = Any()

    @Volatile
    private var track: AudioTrack? = null

    val currentState: PcmPlayerState.Phase
        get() = state.current

    fun play(samples: FloatArray, onDone: () -> Unit) {
        stop()
        if (samples.isEmpty()) {
            onDone()
            return
        }
        val chunkSamples = (sampleRate / 10).coerceAtLeast(1)
        val minBuffer = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_FLOAT,
        )
        val bufferBytes = maxOf(minBuffer, chunkSamples * Float.SIZE_BYTES * 4)
        val audio = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setBufferSizeInBytes(bufferBytes)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        synchronized(lock) {
            track = audio
            state.start()
        }
        audio.play()
        Thread({
            var written = 0
            try {
                while (written < samples.size && track === audio) {
                    val count = minOf(chunkSamples, samples.size - written)
                    val result = audio.write(samples, written, count, AudioTrack.WRITE_BLOCKING)
                    if (result <= 0) break
                    written += result
                }
                drain(audio, written)
            } catch (_: IllegalStateException) {
                // stop() released the track while a write was in flight.
            }
            val finished = synchronized(lock) {
                if (track === audio) {
                    track = null
                    true
                } else {
                    false
                }
            }
            if (!finished) return@Thread
            runCatching {
                audio.stop()
                audio.release()
            }
            state.stop()
            onDone()
        }, "burrow-pcm-player").start()
    }

    private fun drain(audio: AudioTrack, writtenFrames: Int) {
        if (writtenFrames <= 0) return
        val deadline = SystemClock.elapsedRealtime() +
            (writtenFrames * 1000L / sampleRate.coerceAtLeast(1)) + 2_000L
        while (track === audio &&
            audio.playbackHeadPosition < writtenFrames &&
            SystemClock.elapsedRealtime() < deadline
        ) {
            Thread.sleep(10)
        }
    }

    fun pause() {
        state.pause()
        runCatching { track?.pause() }
    }

    fun resume() {
        state.resume()
        runCatching { track?.play() }
    }

    fun stop() {
        val audio = synchronized(lock) {
            val current = track
            track = null
            current
        }
        state.stop()
        if (audio != null) {
            runCatching {
                audio.pause()
                audio.flush()
                audio.release()
            }
        }
    }

    override fun close() {
        stop()
    }
}
