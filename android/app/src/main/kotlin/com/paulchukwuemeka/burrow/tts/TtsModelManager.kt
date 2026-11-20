package com.paulchukwuemeka.burrow.tts

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import android.util.Log

/** One file of a voice, with the size and hash it must have on disk. */
data class ModelFile(
    val name: String,
    val sizeBytes: Long,
    val sha256: String,
    /** Direct URL when the file is downloaded alone; null when it comes from an archive. */
    val url: String? = null,
)

/** A whole downloadable voice: its directory and the files that must be inside. */
data class ModelSpec(
    val dirName: String,
    val files: List<ModelFile>,
    /** When set, [files] are extracted from this archive instead of fetched one by one. */
    val archive: ArchiveSpec? = null,
)

/** One compressed bundle that carries every file of a voice. */
data class ArchiveSpec(
    val url: String,
    val sizeBytes: Long,
    val sha256: String,
)

enum class ModelStatus { Missing, Downloaded }

/** Downloads one file, replacing only what the model manager hands it. */
interface Downloader {
    fun download(url: String, dest: File, onProgress: (Long, Long) -> Unit): Boolean
}

/**
 * Owns the neural models on disk: download to a `.part` file, verify the pinned
 * size and hash, then rename. A partial or corrupt file reads as [Missing].
 */
class TtsModelManager(
    private val rootDir: File,
    private val downloader: Downloader,
    private val specs: Map<String, ModelSpec> = mapOf(
        "neural:" to ParadeeManifest.SPEC,
        "piper:" to PiperManifest.SPEC,
    ),
) {
    private var cachedKey: String? = null
    private var cachedStatus: ModelStatus = ModelStatus.Missing

    fun modelDir(voiceId: String): File = File(rootDir, specFor(voiceId)?.dirName ?: voiceId)

    @Synchronized
    fun status(voiceId: String): ModelStatus {
        val spec = specFor(voiceId) ?: return ModelStatus.Missing
        val dir = File(rootDir, spec.dirName)
        val files = spec.files.map { File(dir, it.name) }
        if (files.any { !it.isFile }) return remember(voiceId, files, ModelStatus.Missing)
        if (files.any { file -> spec.files.first { it.name == file.name }.sizeBytes != file.length() }) {
            return remember(voiceId, files, ModelStatus.Missing)
        }
        val key = keyOf(voiceId, files)
        if (key == cachedKey) return cachedStatus
        val valid = spec.files.all { modelFile ->
            val file = File(dir, modelFile.name)
            sha256(file).equals(modelFile.sha256, ignoreCase = true)
        }
        return remember(voiceId, files, if (valid) ModelStatus.Downloaded else ModelStatus.Missing)
    }

    fun download(voiceId: String, onProgress: (Long, Long) -> Unit): Boolean {
        val spec = specFor(voiceId) ?: return false
        val dir = File(rootDir, spec.dirName)
        if (!dir.isDirectory && !dir.mkdirs()) return false
        return if (spec.archive != null) {
            downloadArchive(spec, dir, onProgress)
        } else {
            downloadFiles(spec, dir, onProgress)
        }
    }

    fun delete(voiceId: String): Boolean {
        val spec = specFor(voiceId) ?: return false
        val dir = File(rootDir, spec.dirName)
        spec.files.forEach { File(dir, it.name).delete() }
        spec.archive?.let { File(dir, "voice.tar.bz2").delete() }
        return spec.files.none { File(dir, it.name).exists() }
    }

    private fun downloadFiles(
        spec: ModelSpec,
        dir: File,
        onProgress: (Long, Long) -> Unit,
    ): Boolean {
        for (modelFile in spec.files) {
            val url = modelFile.url ?: return false
            val part = File(dir, modelFile.name + ".part")
            if (part.isFile && part.length() > modelFile.sizeBytes) part.delete()
            if (!downloader.download(url, part, onProgress)) return false
            if (!accept(part, modelFile)) return false
            if (!replace(part, File(dir, modelFile.name))) return false
        }
        return true
    }

    private fun downloadArchive(
        spec: ModelSpec,
        dir: File,
        onProgress: (Long, Long) -> Unit,
    ): Boolean {
        val archive = spec.archive ?: return false
        val part = File(dir, ARCHIVE_NAME + ".part")
        if (part.isFile && part.length() > archive.sizeBytes) part.delete()
        if (!downloader.download(archive.url, part, onProgress)) return false
        if (part.length() != archive.sizeBytes) {
            part.delete()
            return false
        }
        if (!sha256(part).equals(archive.sha256, ignoreCase = true)) {
            part.delete()
            return false
        }
        val ok = VoiceArchive.extract(part, dir, spec.files)
        part.delete()
        return ok
    }

    private fun accept(file: File, modelFile: ModelFile): Boolean {
        if (!file.isFile || file.length() != modelFile.sizeBytes) {
            file.delete()
            return false
        }
        if (!sha256(file).equals(modelFile.sha256, ignoreCase = true)) {
            file.delete()
            return false
        }
        return true
    }

    private fun replace(part: File, target: File): Boolean {
        if (target.exists() && !target.delete()) return false
        return part.renameTo(target)
    }

    private fun specFor(voiceId: String): ModelSpec? =
        specs.entries.firstOrNull { voiceId.startsWith(it.key) }?.value

    @Synchronized
    private fun remember(voiceId: String, files: List<File>, status: ModelStatus): ModelStatus {
        cachedKey = keyOf(voiceId, files)
        cachedStatus = status
        return status
    }

    private fun keyOf(voiceId: String, files: List<File>): String =
        buildString {
            files.forEach { file ->
                append(file.path).append('|').append(file.lastModified()).append(':').append(file.length())
            }
        }

    companion object {
        const val ARCHIVE_NAME = "voice.tar.bz2"
    }
}

internal fun sha256(file: File): String {
    val digest = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            digest.update(buffer, 0, read)
        }
    }
    return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xFF) }
}

/** Resumable HTTP download with a progress callback. */
class HttpDownloader : Downloader {
    override fun download(url: String, dest: File, onProgress: (Long, Long) -> Unit): Boolean {
        var existing = if (dest.isFile) dest.length() else 0L
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = true
            if (existing > 0) setRequestProperty("Range", "bytes=$existing-")
        }
        try {
            val code = connection.responseCode
            if (code != HttpURLConnection.HTTP_OK &&
                code != HttpURLConnection.HTTP_PARTIAL
            ) {
                Log.w("HttpDownloader", "HTTP $code for $url")
                return false
            }
            val resume = code == HttpURLConnection.HTTP_PARTIAL && existing > 0
            if (!resume) {
                existing = 0
                dest.delete()
            }
            val contentLength = connection.contentLengthLong
            val total = if (contentLength > 0) contentLength + existing else -1
            dest.parentFile?.mkdirs()
            connection.inputStream.use { input ->
                FileOutputStream(dest, resume).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var done = existing
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                        done += read
                        onProgress(done, total)
                    }
                }
            }
            return true
        } catch (error: IOException) {
            Log.w("HttpDownloader", "failed to download $url", error)
            return false
        } finally {
            connection.disconnect()
        }
    }
}
