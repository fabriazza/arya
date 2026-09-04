package dev.arya.arya.ondevice

import android.content.Context
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * On-demand model download for the two on-device ML models (spec section 9:
 * "app must handle downloads transparently") - unlike iOS's WhisperKit/
 * LLM.swift (which both auto-download), whisper.cpp's and llama.cpp's
 * Android JNI bindings only accept a local file path, so Arya has to
 * fetch+cache the files itself. Downloads once into app-private storage
 * (`filesDir/models/`), reused on every subsequent app launch.
 */
object ModelDownloader {
    private const val BUFFER_SIZE = 64 * 1024

    fun modelsDir(context: Context): File =
        File(context.filesDir, "models").apply { mkdirs() }

    /**
     * Downloads [url] to [destination] if it doesn't already exist. Blocking
     * - callers should run this on a background dispatcher (both
     * WhisperWrapper and LlmWrapper already do, via their own coroutine
     * scopes).
     */
    fun ensureDownloaded(url: String, destination: File, expectedSha256: String? = null) {
        if (destination.exists() && destination.length() > 0 &&
            (expectedSha256 == null || sha256(destination) == expectedSha256)) return
        destination.delete()

        val tempFile = File(destination.parentFile, "${destination.name}.part")
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.instanceFollowRedirects = true
        connection.connect()

        try {
            check(connection.responseCode in 200..299) {
                "Model download failed: HTTP ${connection.responseCode} for $url"
            }
            connection.inputStream.use { input ->
                tempFile.outputStream().use { output ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    while (true) {
                        val read = input.read(buffer)
                        if (read == -1) break
                        output.write(buffer, 0, read)
                    }
                }
            }
            if (expectedSha256 != null) {
                check(sha256(tempFile) == expectedSha256) { "Model checksum mismatch for $url" }
            }
            check(tempFile.renameTo(destination)) { "Could not promote downloaded model" }
        } finally {
            connection.disconnect()
            tempFile.delete()
        }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(BUFFER_SIZE)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
