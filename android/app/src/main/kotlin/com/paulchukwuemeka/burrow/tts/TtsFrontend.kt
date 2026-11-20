package com.paulchukwuemeka.burrow.tts

import android.content.Context

/** Text frontend for the neural engines. Speech runs in the foreground service. */
object TtsFrontend {
    @Volatile
    private var initialized = false

    /** Loads the Rust library from the downloaded engine pack. */
    @Synchronized
    fun initialize(context: Context) {
        if (initialized) return
        EnginePackManager.get(context).loadAll()
        initialized = true
    }

    external fun nativePhonemize(text: String, british: Boolean): Array<IntArray>

    fun phonemize(text: String, british: Boolean): Array<IntArray> =
        nativePhonemize(text, british)

    external fun nativePiperPhonemes(text: String, british: Boolean): Array<IntArray>

    fun piperPhonemes(text: String, british: Boolean): Array<IntArray> =
        nativePiperPhonemes(text, british)
}
