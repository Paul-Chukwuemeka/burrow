package com.paulchukwuemeka.burrow.tts

/** Text frontend for the neural engines. Speech runs in the foreground service. */
object TtsFrontend {
    init {
        System.loadLibrary("rust_lib_burrow")
    }

    external fun nativePhonemize(text: String, british: Boolean): Array<IntArray>

    fun phonemize(text: String, british: Boolean): Array<IntArray> =
        nativePhonemize(text, british)
}
