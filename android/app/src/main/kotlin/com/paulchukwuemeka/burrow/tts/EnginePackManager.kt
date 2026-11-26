package com.paulchukwuemeka.burrow.tts

import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipFile

data class PackInfo(val fileName: String, val sha256: String, val size: Long)

data class EngineManifest(val version: Int, val packs: Map<String, PackInfo>) {
    companion object {
        fun parse(text: String): EngineManifest {
            var version = 0
            val packs = mutableMapOf<String, PackInfo>()
            for (line in text.lineSequence()) {
                val row = line.trim()
                if (row.isEmpty()) continue
                if (row.startsWith("version=")) {
                    version = row.removePrefix("version=").toIntOrNull() ?: 0
                    continue
                }
                val separator = row.indexOf('=')
                if (separator < 0) continue
                val abi = row.substring(0, separator)
                val fields = row.substring(separator + 1).split('|')
                if (fields.size != 3) continue
                val size = fields[2].toLongOrNull() ?: continue
                packs[abi] = PackInfo(fields[0], fields[1], size)
            }
            return EngineManifest(version, packs)
        }
    }
}

/**
 * Downloads and unpacks the native speech libraries on first neural use.
 *
 * The large speech libraries live in one ZIP per ABI, pinned by a SHA-256 in
 * the manifest. The Rust library is not part of the pack: it is the only
 * content parser, ships in the APK, and is loaded from there when the pack is
 * missing. System TTS stays available while the pack is missing or being
 * downloaded.
 */
class EnginePackManager(
    private val context: Context,
    private val baseUrl: String = DEFAULT_BASE_URL,
    private val abi: String = Build.SUPPORTED_ABIS.firstOrNull() ?: "",
    private val fetch: (String, File, (Long, Long) -> Unit) -> Boolean =
        { url, dest, progress -> HttpDownloader().download(url, dest, progress) },
) {
    val dir: File get() = File(context.filesDir, "engine-pack")
    val libDir: File get() = File(dir, "lib")

    fun isReady(): Boolean = LIBRARIES.all { File(libDir, it).isFile }

    @Synchronized
    fun ensureReady(onProgress: (Long, Long) -> Unit): Boolean {
        if (isReady()) return true
        val text = fetchText(baseUrl + MANIFEST) ?: return false
        val info = EngineManifest.parse(text).packs[abi]
        if (info == null) {
            Log.w(TAG, "no engine pack for abi=$abi in manifest")
            return false
        }
        if (!dir.isDirectory && !dir.mkdirs()) return false
        val zip = File(dir, info.fileName.substringAfterLast('/'))
        if (!fetch(baseUrl + info.fileName, zip, onProgress)) return false
        if (zip.length() != info.size ||
            !sha256(zip).equals(info.sha256, ignoreCase = true)
        ) {
            Log.w(TAG, "engine pack failed verification")
            zip.delete()
            return false
        }
        val extracted = extract(zip, libDir)
        zip.delete()
        return extracted && isReady()
    }

    /** Absolute paths of the downloaded speech libraries. */
    fun paths(): Map<String, String> =
        LIBRARIES.associateWith { File(libDir, it).absolutePath }

    /** Loads a pack library, or the APK copy when the pack does not carry it. */
    fun loadLibrary(name: String) {
        val path = File(libDir, name)
        if (path.isFile) {
            System.load(path.absolutePath)
        } else {
            System.loadLibrary(name.removePrefix("lib").removeSuffix(".so"))
        }
    }

    private var loaded = false

    @Synchronized
    fun loadAll() {
        if (loaded) return
        for (name in LOAD_ORDER) {
            try {
                loadLibrary(name)
            } catch (error: Throwable) {
                Log.w(TAG, "could not load $name", error)
            }
        }
        loaded = true
    }

    private fun fetchText(url: String): String? = try {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 15_000
        connection.inputStream.bufferedReader().use { it.readText() }
    } catch (error: Exception) {
        Log.w(TAG, "cannot fetch $url", error)
        null
    }

    private fun extract(zip: File, target: File): Boolean {
        if (!target.isDirectory && !target.mkdirs()) return false
        return try {
            ZipFile(zip).use { archive ->
                for (name in LIBRARIES) {
                    val entry = archive.getEntry(name) ?: return false
                    val destination = File(target, name)
                    archive.getInputStream(entry).use { input ->
                        FileOutputStream(destination).use { output -> input.copyTo(output) }
                    }
                }
            }
            true
        } catch (error: Exception) {
            Log.w(TAG, "could not unpack engine pack", error)
            false
        }
    }

    companion object {
        private const val TAG = "EnginePack"
        const val DEFAULT_BASE_URL = "http://192.168.1.20:8000/"
        const val MANIFEST = "engine-packs.txt"
        /** Libraries that the downloaded pack must contain. */
        val LIBRARIES = listOf(
            "libsherpa-onnx-jni.so",
            "libonnxruntime.so",
        )
        private const val BUNDLED_RUST_LIBRARY = "librust_lib_burrow.so"
        private val LOAD_ORDER = listOf(
            "libonnxruntime.so",
            "libsherpa-onnx-jni.so",
            BUNDLED_RUST_LIBRARY,
        )

        @Volatile
        private var shared: EnginePackManager? = null

        fun get(context: Context): EnginePackManager =
            shared ?: synchronized(this) {
                shared ?: EnginePackManager(context.applicationContext).also { shared = it }
            }
    }
}
