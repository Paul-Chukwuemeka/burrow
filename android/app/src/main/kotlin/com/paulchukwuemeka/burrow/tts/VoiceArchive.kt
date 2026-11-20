package com.paulchukwuemeka.burrow.tts

import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

/** Extracts named files from a `.tar.bz2` voice bundle, verifying each one. */
object VoiceArchive {
    fun extract(archive: File, dir: File, files: List<ModelFile>): Boolean {
        val wanted = files.associateBy { it.name }
        val found = mutableSetOf<String>()
        try {
            BZip2CompressorInputStream(FileInputStream(archive)).use { compressed ->
                TarArchiveInputStream(compressed).use { tar ->
                    while (true) {
                        val entry = tar.nextEntry ?: break
                        if (!entry.isFile) continue
                        val name = entry.name.substringAfterLast('/')
                        val modelFile = wanted[name] ?: continue
                        val part = File(dir, "$name.part")
                        FileOutputStream(part).use { output -> tar.copyTo(output) }
                        if (part.length() != modelFile.sizeBytes ||
                            !sha256(part).equals(modelFile.sha256, ignoreCase = true)
                        ) {
                            part.delete()
                            return false
                        }
                        val target = File(dir, name)
                        if (target.exists() && !target.delete()) return false
                        if (!part.renameTo(target)) return false
                        found += name
                        if (found.size == wanted.size) break
                    }
                }
            }
        } catch (_: Exception) {
            return false
        }
        return found.size == wanted.size
    }
}
