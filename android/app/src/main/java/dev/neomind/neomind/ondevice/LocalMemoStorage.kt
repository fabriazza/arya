package dev.neomind.neomind.ondevice

import android.content.Context
import java.io.File

/**
 * Sandbox file layout for local ("Full Privacy") mode content - keyed by
 * the memo's uuid (generated server-side up front and threaded through as
 * a hidden `memo[id]` field / bridge message `memoId`, see PLAN.md "Local
 * content & sequencing"). Raw content written here is NEVER uploaded -
 * only the derived metadata (title/category/tags/summary) produced by
 * LlmWrapper leaves the device, via the normal Rails form submit. Mirrors
 * iOS's LocalMemoStorage.swift.
 *
 * NOTE: this is deliberately just a filesystem convention for Phase 4 - it
 * does not build the on-device SQLite index/sync described in the spec's
 * Phase 5.
 */
object LocalMemoStorage {
    private fun memoDirectory(context: Context, memoId: String): File {
        val dir = File(File(context.filesDir, "NeoMindMemos"), memoId)
        dir.mkdirs()
        return dir
    }

    fun audioFile(context: Context, memoId: String): File =
        File(memoDirectory(context, memoId), "audio.wav")

    fun imageFile(context: Context, memoId: String, extension: String = "jpg"): File =
        File(memoDirectory(context, memoId), "image.$extension")

    fun documentFile(context: Context, memoId: String, extension: String = "pdf"): File =
        File(memoDirectory(context, memoId), "document.$extension")
}
