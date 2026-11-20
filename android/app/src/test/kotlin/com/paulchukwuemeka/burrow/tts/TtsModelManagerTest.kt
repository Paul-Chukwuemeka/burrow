package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class TtsModelManagerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val helloSpec = ModelSpec(
        dirName = "hello",
        fileName = "hello.bin",
        url = "https://example.test/hello.bin",
        sizeBytes = 11,
        sha256 = "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9",
    )

    @Test
    fun rejects_a_file_with_the_wrong_hash() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("bad"))
        assertFalse(manager.download("neural:af_heart") { _, _ -> })
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    @Test
    fun accepts_a_file_with_the_right_hash() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello world"), helloSpec)
        assertTrue(manager.download("neural:af_heart") { _, _ -> })
        assertEquals(ModelStatus.Downloaded, manager.status("neural:af_heart"))
        assertTrue(File(manager.modelDir("neural:af_heart"), "hello.bin").isFile)
    }

    @Test
    fun reports_a_truncated_file_as_missing() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello"), helloSpec)
        manager.download("neural:af_heart") { _, _ -> }
        val file = File(manager.modelDir("neural:af_heart"), "hello.bin")
        file.writeText("hel")
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    @Test
    fun delete_removes_the_model() {
        val manager = TtsModelManager(tmp.root, fakeDownloader("hello world"), helloSpec)
        assertTrue(manager.download("neural:af_heart") { _, _ -> })
        assertTrue(manager.delete("neural:af_heart"))
        assertEquals(ModelStatus.Missing, manager.status("neural:af_heart"))
    }

    private fun fakeDownloader(content: String) = object : Downloader {
        override fun download(
            url: String,
            dest: File,
            onProgress: (Long, Long) -> Unit,
        ): Boolean {
            dest.parentFile?.mkdirs()
            dest.writeText(content)
            onProgress(content.length.toLong(), content.length.toLong())
            return true
        }
    }
}
