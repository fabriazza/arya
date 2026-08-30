package dev.arya.arya.ondevice

import android.content.Context
import androidx.room.Room
import kotlinx.serialization.json.Json
import kotlinx.serialization.encodeToString
import kotlinx.serialization.decodeFromString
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
 * Phase 5 (see PLAN.md Phase 5) adds the on-device SQLite index + sync
 * bookkeeping below (see LocalMemoDatabase.kt for the Room entity/DAO),
 * alongside the Phase 4 file-path helpers.
 */
object LocalMemoStorage {
    private fun memoDirectory(context: Context, memoId: String): File {
        val dir = File(File(context.filesDir, "AryaMemos"), memoId)
        dir.mkdirs()
        return dir
    }

    fun audioFile(context: Context, memoId: String): File =
        File(memoDirectory(context, memoId), "audio.wav")

    fun imageFile(context: Context, memoId: String, extension: String = "jpg"): File =
        File(memoDirectory(context, memoId), "image.$extension")

    fun documentFile(context: Context, memoId: String, extension: String = "pdf"): File =
        File(memoDirectory(context, memoId), "document.$extension")

    // MARK: - Phase 5: on-device SQLite index + sync

    @Volatile private var db: LocalMemoDatabase? = null

    private fun database(context: Context): LocalMemoDatabase =
        db ?: synchronized(this) {
            db ?: Room.databaseBuilder(
                context.applicationContext,
                LocalMemoDatabase::class.java,
                "local_memos.db"
            ).build().also { db = it }
        }

    /**
     * Highest `updated_at` this device has confirmed synced from the
     * server - used as bridge--sync's `pullState` reply so the next pull
     * only asks Rails for what's changed since (see
     * `MemosController#sync`'s `updated_since` param). `null` triggers a
     * full pull (e.g. first launch, or a fresh install).
     */
    suspend fun latestUpdatedAt(context: Context): String? {
        val value = database(context).localMemoDao().latestUpdatedAtRaw()
        return value.takeIf { it.isNotEmpty() }
    }

    /**
     * Upserts a pull payload (see `SyncMemoPayload`) into the local index.
     * A pull always reflects server-confirmed state, so this also clears
     * any pending-push bookkeeping for that id - even if the row started
     * life as a `queueChange`-created placeholder (the create it was
     * queuing has now visibly succeeded server-side).
     */
    suspend fun applyPull(context: Context, memos: List<SyncMemoPayload>) {
        val dao = database(context).localMemoDao()
        for (memo in memos) {
            val existing = dao.find(memo.id) ?: LocalMemoRecord.empty(memo.id)
            dao.upsert(
                existing.copy(
                    title = memo.title,
                    category = memo.category,
                    summary = memo.summary,
                    tags = Json.encodeToString(memo.tags),
                    privacyMode = memo.privacyMode,
                    contentType = memo.contentType,
                    processingStatus = memo.processingStatus,
                    createdAt = memo.createdAt,
                    updatedAt = memo.updatedAt,
                    syncState = "synced",
                    pendingMethod = null,
                    pendingPath = null,
                    pendingParams = null,
                    lastSyncError = null
                )
            )
        }
    }

    /**
     * Rows queued by `queueChange` (or a previous push attempt that
     * failed) that still need to reach the server - see
     * `SyncComponent.handlePendingChanges`.
     */
    suspend fun pendingChanges(context: Context): List<PendingChange> {
        return database(context).localMemoDao().pending().mapNotNull { record ->
            val method = record.pendingMethod ?: return@mapNotNull null
            val path = record.pendingPath ?: return@mapNotNull null
            val paramsJson = record.pendingParams ?: return@mapNotNull null
            val params = try {
                Json.decodeFromString<Map<String, ParamValue>>(paramsJson)
            } catch (e: Exception) {
                return@mapNotNull null
            }
            PendingChange(record.id, method, path, params)
        }
    }

    /**
     * Records an offline-create (or, generically, any) change that
     * couldn't reach the server yet - see PLAN.md decision 1
     * ("additive queue-on-failure") and sync_controller.js's
     * `queueChange` message. `params` is stored verbatim (as JSON) and
     * replayed as-is later, so this doesn't need to understand the memo's
     * fields itself.
     */
    suspend fun queueChange(context: Context, method: String, path: String, params: Map<String, ParamValue>) {
        val id = (params["memo[id]"] as? ParamValue.Str)?.value ?: return
        val dao = database(context).localMemoDao()
        val existing = dao.find(id) ?: LocalMemoRecord.empty(id)
        dao.upsert(
            existing.copy(
                syncState = "pending",
                pendingMethod = method,
                pendingPath = path,
                pendingParams = Json.encodeToString(params)
            )
        )
    }

    /**
     * Marks a pushed change as settled (success) or leaves it queued for
     * the next sync pass (failure) - see `SyncComponent.handlePushResult`.
     */
    suspend fun markPushResult(context: Context, id: String, success: Boolean) {
        val dao = database(context).localMemoDao()
        val existing = dao.find(id) ?: return
        dao.upsert(
            if (success) {
                // Real metadata (title/category/etc) for this id arrives
                // on the next pull, once the server confirms it - this
                // just stops it from being replayed again.
                existing.copy(
                    syncState = "synced", pendingMethod = null, pendingPath = null,
                    pendingParams = null, lastSyncError = null
                )
            } else {
                existing.copy(lastSyncError = "push failed, will retry next sync")
            }
        )
    }

    /**
     * Phase 6, decision 7: appends an on-device image classification
     * description to this memo's local `metadata` column - kept separate
     * from its OCR text (which goes through the normal sourceText/
     * text_content path instead, same as every other content type).
     * Ready for Phase 8's local embedding step; this column isn't part of
     * the sync payload either direction (see PLAN.md Phase 6 decision 7's
     * "Sync scope note") so it never leaves the device. Creates the
     * `local_memos` row if this memo hasn't been synced/queued yet (e.g.
     * still on the creation form, before its first `queueChange`/pull).
     */
    suspend fun appendImageDescription(context: Context, memoId: String, description: String) {
        if (description.isEmpty()) return

        val dao = database(context).localMemoDao()
        val existing = dao.find(memoId) ?: LocalMemoRecord.empty(memoId)

        val metadata = try {
            org.json.JSONObject(existing.metadata)
        } catch (e: Exception) {
            org.json.JSONObject()
        }
        val images = metadata.optJSONArray("images") ?: org.json.JSONArray()
        images.put(org.json.JSONObject().put("description", description))
        metadata.put("images", images)

        dao.upsert(existing.copy(metadata = metadata.toString()))
    }
}
