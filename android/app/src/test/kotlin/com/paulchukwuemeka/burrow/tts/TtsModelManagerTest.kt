package com.paulchukwuemeka.burrow.tts

import org.apache.commons.compress.archivers.tar.TarArchiveEntry
import org.apache.commons.compress.archivers.tar.TarArchiveOutputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest

class TtsModelManagerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val helloSpec = ModelSpec(
        dirName = "hello",
        files = listOf(
            ModelFile(
                name = "hello.bin",
                sizeBytes = 11,
                sha256 = shaOf("hello world"),
                url = "https://example.test/hello.bin",
            ),
        ),
    )

    private val specs = mapOf("neural:" to helloSpec)

    @Test
    fun rejects_a_file_with_the_wrong_hash() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("bad"), specs)
        assertFalse(manager.download("neural:af_heart") { _, _ -> })
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    @Test
    fun accepts_a_file_with_the_right_hash() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello world"), specs)
        assertTrue(manager.download("neural:af_heart") { _, _ -> })
        assertEquals(ModelStatus.Downloaded, manager.status("neural:af_heart"))
        assertTrue(File(manager.modelDir("neural:af_heart"), "hello.bin").isFile)
    }

    @Test
    fun reports_a_truncated_file_as_missing() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello world"), specs)
        manager.download("neural:af_heart") { _, _ -> }
        File(manager.modelDir("neural:af_heart"), "hello.bin").writeText("hel")
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    @Test
    fun delete_removes_the_model() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello world"), specs)
        assertTrue(manager.download("neural:af_heart") { _, _ -> })
        assertTrue(manager.delete("neural:af_heart"))
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    @Test
    fun extracts_a_voice_from_an_archive() {
        val payload = "hello world"
        val archive = tarBz2("bundle/first.bin" to payload)
        val spec = ModelSpec(
            dirName = "piper-ljspeech-medium",
            files = listOf(
                ModelFile("first.bin", payload.length.toLong(), shaOf(payload)),
            ),
            archive = ArchiveSpec("https://example.test/voice.tar.bz2", archive.size.toLong(), shaOf(archive)),
        )
        val manager = TtsModelManager(
            tmp.root,
            fakeBytesDownloader(archive),
            mapOf("piper:" to spec),
        )
        assertTrue(manager.download("piper:ljspeech") { _, _ -> })
        assertEquals(ModelStatus.Downloaded, manager.status("piper:ljspeech"))
        assertTrue(File(manager.modelDir("piper:ljspeech"), "first.bin").isFile)
    }

    private fun fakeDownloader(content: String) = fakeBytesDownloader(content.toByteArray())

    private fun fakeBytesDownloader(bytes: ByteArray) = object : Downloader {
        override fun download(
            url: String,
            dest: File,
            onProgress: (Long, Long) -> Unit,
        ): Boolean {
            dest.parentFile?.mkdirs()
            dest.writeBytes(bytes)
            onProgress(bytes.size.toLong(), bytes.size.toLong())
            return true
        }
    }

    private fun tarBz2(entry: Pair<String, String>): ByteArray {
        val bytes = ByteArrayOutputStream()
        BZip2CompressorOutputStream(bytes).use { compressed ->
            TarArchiveOutputStream(compressed).use { tar ->
                val data = entry.second.toByteArray()
                tar.putArchiveEntry(TarArchiveEntry(entry.first).apply { size = data.size.toLong() })
                tar.write(data)
                tar.closeArchiveEntry()
            }
        }
        return bytes.toByteArray()
    }

    private fun shaOf(text: String) = shaOf(text.toByteArray())

    private fun shaOf(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256")
            .digest(bytes)
            .joinToString("") { "%02x".format(it.toInt() and 0xFF) }
}
