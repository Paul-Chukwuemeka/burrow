package com.paulchukwuemeka.burrow.tts

import org.junit.Assert.assertEquals
import org.junit.Test

class EnginePackTest {
    @Test
    fun parses_the_manifest() {
        val manifest = EngineManifest.parse(
            "version=1\n" +
                "arm64-v8a=engine-pack-arm64-v8a-v1.zip|abc123|27556675\n" +
                "x86_64=engine-pack-x86_64-v1.zip|def456|30048168\n",
        )
        assertEquals(1, manifest.version)
        assertEquals("engine-pack-arm64-v8a-v1.zip", manifest.packs["arm64-v8a"]?.fileName)
        assertEquals("abc123", manifest.packs["arm64-v8a"]?.sha256)
        assertEquals(27_556_675L, manifest.packs["arm64-v8a"]?.size)
        assertEquals(2, manifest.packs.size)
    }

    @Test
    fun ignores_blank_and_malformed_lines() {
        val manifest = EngineManifest.parse(
            "version=2\n\nbad line\narm64-v8a=pack.zip|hash|42\nx86_64=broken\n",
        )
        assertEquals(2, manifest.version)
        assertEquals(1, manifest.packs.size)
    }
}
