package com.paulchukwuemeka.burrow.tts

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

enum class ModelStatus { Missing, Downloaded }

/** Downloads one file, replacing only what the model manager hands it. */
interface Downloader {
    fun download(url: String, dest: File, onProgress: (Long, Long) -> Unit): Boolean
}

/**
 * Owns the neural model on disk: download to a `.part` file, verify the pinned
 * size and hash, then rename. A partial or corrupt file reads as [Missing].
 */
class TtsModelManager(
    private val rootDir: File,
    private val downloader: Downloader,
    private val spec: ModelSpec = ParadeeManifest.SPEC,
) {
    private var cachedFile: File? = null
    private var cachedStamp: Long = 0
    private var cachedStatus: ModelStatus = ModelStatus.Missing

    fun modelDir(voiceId: String): File = File(rootDir, spec.dirName)

    @Synchronized
    fun status(voiceId: String): ModelStatus {
        if (!isNeural(voiceId)) return ModelStatus.Missing
        val file = modelFile(voiceId)
        if (!file.isFile || file.length() != spec.sizeBytes) {
            cachedFile = file
            cachedStamp = stamp(file)
            cachedStatus = ModelStatus.Missing
            return ModelStatus.Missing
        }
        val stamp = stamp(file)
        if (file == cachedFile && stamp == cachedStamp) return cachedStatus
        cachedFile = file
        cachedStamp = stamp
        cachedStatus =
            if (sha256(file).equals(spec.sha256, ignoreCase = true)) {
                ModelStatus.Downloaded
            } else {
                ModelStatus.Missing
            }
        return cachedStatus
    }

    fun download(voiceId: String, onProgress: (Long, Long) -> Unit): Boolean {
        if (!isNeural(voiceId)) return false
        val dir = modelDir(voiceId)
        if (!dir.isDirectory && !dir.mkdirs()) return false
        val part = partFile(voiceId)
        if (part.isFile && part.length() > spec.sizeBytes) part.delete()
        if (!downloader.download(spec.url, part, onProgress)) return false
        if (!part.isFile || part.length() != spec.sizeBytes) {
            part.delete()
            return false
        }
        if (!sha256(part).equals(spec.sha256, ignoreCase = true)) {
            part.delete()
            return false
        }
        val model = modelFile(voiceId)
        if (model.exists()) model.delete()
        return part.renameTo(model)
    }

    fun delete(voiceId: String): Boolean {
        if (!isNeural(voiceId)) return false
        partFile(voiceId).delete()
        val model = modelFile(voiceId)
        return !model.exists() || model.delete()
    }

    private fun modelFile(voiceId: String) = File(modelDir(voiceId), spec.fileName)

    private fun partFile(voiceId: String) = File(modelDir(voiceId), spec.fileName + ".part")

    private fun isNeural(voiceId: String) = voiceId.startsWith("neural:")

    private fun stamp(file: File) = file.lastModified() * 31 + file.length()
}

private fun sha256(file: File): String {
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
        } catch (_: IOException) {
            return false
        } finally {
            connection.disconnect()
        }
    }
}
