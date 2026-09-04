package dev.arya.arya.ondevice

import android.content.Context
import androidx.room.Room
import androidx.room.migration.Migration
import androidx.room.withTransaction
import androidx.sqlite.db.SupportSQLiteDatabase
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
    private val MIGRATION_1_2 = object : Migration(1, 2) {
        override fun migrate(db: SupportSQLiteDatabase) {
            db.execSQL("ALTER TABLE local_memos ADD COLUMN searchText TEXT")
            db.execSQL("ALTER TABLE local_memos ADD COLUMN embeddingVersion TEXT")
        }
    }
    private val MIGRATION_2_3 = object : Migration(2, 3) {
        override fun migrate(db: SupportSQLiteDatabase) {
            db.execSQL("CREATE TABLE IF NOT EXISTS sync_state (`key` TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(`key`))")
        }
    }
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

    // Collision-safe paths for Phase 7 multi-attachment manifests - mirrors
    // iOS's `LocalMemoStorage.attachmentURL`.
    fun attachmentFile(context: Context, memoId: String, kind: String, extension: String): File =
        File(memoDirectory(context, memoId), "$kind-${java.util.UUID.randomUUID()}.$extension")

    fun textFile(context: Context, memoId: String) = File(memoDirectory(context, memoId), "text.txt")
    suspend fun localText(context: Context, memoId: String): String = textFile(context, memoId).takeIf { it.exists() }?.readText() ?: ""

    // Phase 7: persists the literal typed-text field (content_type "text")
    // into the local content manifest - see plans/phase7.md, architecture mapping §5. Every
    // other capture source has a raw file a cloud job can re-derive text
    // from later; typed text has none, so it must be stored verbatim here
    // to survive a future Local -> Cloud transfer.
    suspend fun writeText(context: Context, memoId: String, text: String) {
        val file = textFile(context, memoId)
        file.writeText(text)
        updateManifest(context, memoId) { it.copy(textFilePath = file.absolutePath) }
    }

    suspend fun registerAudio(context: Context, memoId: String, file: File) {
        updateManifest(context, memoId) { it.copy(audioFilePath = file.absolutePath) }
    }

    suspend fun registerAttachment(context: Context, memoId: String, file: File, kind: String) {
        updateManifest(context, memoId) { record ->
            val existing = record.let { if (kind == "image") it.imageFilePaths else it.documentFilePaths }
            val paths = (try { Json.decodeFromString<List<String>>(existing) } catch (e: Exception) { emptyList() }) + file.absolutePath
            val json = Json.encodeToString(paths)
            if (kind == "image") record.copy(imageFilePaths = json) else record.copy(documentFilePaths = json)
        }
    }

    // Phase 7: raw link URLs (+ fetched title/description, mirrored into
    // local `metadata["links"]`) have no separate file and no cloud job
    // that can regenerate them later, so - like typed text - they must be
    // persisted verbatim as soon as `bridge--local_link_fetcher` fetches
    // them (see plans/phase7.md, architecture mapping §5).
    suspend fun registerLinks(context: Context, memoId: String, entries: List<Triple<String, String, String>>) {
        if (entries.isEmpty()) return

        updateManifest(context, memoId) { record ->
            val urls = (try { Json.decodeFromString<List<String>>(record.linkUrls) } catch (e: Exception) { emptyList() }).toMutableList()
            val metadata = try { org.json.JSONObject(record.metadata) } catch (e: Exception) { org.json.JSONObject() }
            val links = metadata.optJSONArray("links") ?: org.json.JSONArray()
            val existingLinkUrls = (0 until links.length()).mapNotNull { links.optJSONObject(it)?.optString("url") }

            entries.forEach { (url, title, description) ->
                if (!urls.contains(url)) urls.add(url)
                if (!existingLinkUrls.contains(url)) {
                    links.put(org.json.JSONObject().put("url", url).put("title", title).put("description", description))
                }
            }
            metadata.put("links", links)
            record.copy(linkUrls = Json.encodeToString(urls), metadata = metadata.toString())
        }
    }

    suspend fun localLinks(context: Context, memoId: String): List<String> {
        val record = database(context).localMemoDao().find(memoId) ?: return emptyList()
        return try { Json.decodeFromString<List<String>>(record.linkUrls) } catch (e: Exception) { emptyList() }
    }

    /** Everything a Local -> Cloud transfer needs to upload, read once as a
     * snapshot immediately before building the multipart request - see
     * `PrivacyTransitionComponent`. */
    data class ContentManifest(
        val text: String?,
        val linkUrls: List<String>,
        val audioPath: String?,
        val imagePaths: List<String>,
        val documentPaths: List<String>,
        val imageDescriptions: List<String>
    )

    suspend fun contentManifest(context: Context, memoId: String): ContentManifest {
        val record = database(context).localMemoDao().find(memoId)
        val imagePaths = record?.let { try { Json.decodeFromString<List<String>>(it.imageFilePaths) } catch (e: Exception) { emptyList() } } ?: emptyList()
        val documentPaths = record?.let { try { Json.decodeFromString<List<String>>(it.documentFilePaths) } catch (e: Exception) { emptyList() } } ?: emptyList()
        val linkUrls = record?.let { try { Json.decodeFromString<List<String>>(it.linkUrls) } catch (e: Exception) { emptyList() } } ?: emptyList()
        val metadata = record?.let { try { org.json.JSONObject(it.metadata) } catch (e: Exception) { org.json.JSONObject() } } ?: org.json.JSONObject()
        val images = metadata.optJSONArray("images") ?: org.json.JSONArray()
        val descriptions = (0 until images.length()).mapNotNull { images.optJSONObject(it)?.optString("description") }.filter { it.isNotEmpty() }
        val text = record?.textFilePath?.let { path -> File(path).takeIf { it.exists() }?.readText() }

        return ContentManifest(
            text = text, linkUrls = linkUrls, audioPath = record?.audioFilePath,
            imagePaths = imagePaths, documentPaths = documentPaths, imageDescriptions = descriptions
        )
    }

    /** Overwrites (not appends) a memo's manifest with cloud-authoritative
     * content just downloaded/staged by `PrivacyTransitionComponent`'s
     * Cloud -> Local flow - cloud is the source of truth at that point, so
     * unlike `registerAttachment`/`registerLinks` (which accumulate
     * on-device captures), this replaces every content field outright.
     * `imagePaths`/`documentPaths`/`audioPath` must already point at their
     * final (already-moved-into-place) sandbox locations. */
    suspend fun replaceContent(
        context: Context, memoId: String, text: String?, linkUrls: List<String>, audioPath: String?,
        imagePaths: List<String>, documentPaths: List<String>,
        metadataImages: List<Map<String, String>>, metadataLinks: List<Map<String, String>>
    ) {
        var textPath: String? = null
        if (!text.isNullOrEmpty()) {
            val file = textFile(context, memoId)
            file.writeText(text)
            textPath = file.absolutePath
        }

        updateManifest(context, memoId) { record ->
            val metadata = org.json.JSONObject()
            if (metadataImages.isNotEmpty()) {
                val array = org.json.JSONArray()
                metadataImages.forEach { entry -> array.put(org.json.JSONObject(entry)) }
                metadata.put("images", array)
            }
            if (metadataLinks.isNotEmpty()) {
                val array = org.json.JSONArray()
                metadataLinks.forEach { entry -> array.put(org.json.JSONObject(entry)) }
                metadata.put("links", array)
            }
            record.copy(
                textFilePath = textPath, searchText = text, embeddingVersion = null,
                audioFilePath = audioPath,
                imageFilePaths = Json.encodeToString(imagePaths), documentFilePaths = Json.encodeToString(documentPaths),
                linkUrls = Json.encodeToString(linkUrls), metadata = metadata.toString()
            )
        }
    }

    suspend fun localFile(context: Context, memoId: String, kind: String, index: Int): File? {
        val record = database(context).localMemoDao().find(memoId) ?: return null
        val path = when (kind) {
            "audio" -> record.audioFilePath
            "image" -> Json.decodeFromString<List<String>>(record.imageFilePaths).getOrNull(index)
            "document" -> Json.decodeFromString<List<String>>(record.documentFilePaths).getOrNull(index)
            else -> null
        }
        return path?.let(::File)?.takeIf { it.exists() }
    }

    /** Deletes a memo's entire sandbox directory (audio/image/document
     * files, typed-text file) and its SQLite manifest row. Called only
     * after a native transfer finalization confirmation - see
     * `PrivacyTransitionComponent`. Never called speculatively/on failure. */
    suspend fun clearManifest(context: Context, memoId: String) {
        File(File(context.filesDir, "AryaMemos"), memoId).deleteRecursively()
        database(context).localMemoDao().delete(memoId)
        LocalSemanticSearch.delete(memoId)
    }

    private suspend fun updateManifest(context: Context, memoId: String, change: (LocalMemoRecord) -> LocalMemoRecord) {
        val dao = database(context).localMemoDao()
        val existing = dao.find(memoId) ?: LocalMemoRecord.empty(memoId)
        dao.upsert(change(existing))
    }

    // MARK: - Phase 5: on-device SQLite index + sync

    @Volatile private var db: LocalMemoDatabase? = null

    private fun database(context: Context): LocalMemoDatabase =
        db ?: synchronized(this) {
            db ?: Room.databaseBuilder(
                context.applicationContext,
                LocalMemoDatabase::class.java,
                "local_memos.db"
            ).addMigrations(MIGRATION_1_2, MIGRATION_2_3).build().also { db = it }
        }

    suspend fun saveSearchText(context: Context, memoId: String, text: String) {
        updateManifest(context, memoId) { it.copy(searchText = text, embeddingVersion = null) }
    }

    suspend fun markEmbeddingVersion(context: Context, memoId: String, version: String) {
        updateManifest(context, memoId) { it.copy(embeddingVersion = version) }
    }

    suspend fun localRecords(context: Context): List<LocalMemoRecord> =
        database(context).localMemoDao().localRecords()

    suspend fun localRecords(context: Context, ids: List<String>): List<LocalMemoRecord> {
        if (ids.isEmpty()) return emptyList()
        val records = database(context).localMemoDao().findAll(ids).associateBy { it.id }
        return ids.mapNotNull(records::get)
    }

    suspend fun invalidateEmbeddingVersions(context: Context) {
        database(context).localMemoDao().invalidateEmbeddingVersions()
    }

    /**
     * Highest `updated_at` this device has confirmed synced from the
     * server - used as bridge--sync's `pullState` reply so the next pull
     * only asks Rails for what's changed since (see
     * `MemosController#sync`'s `updated_since` param). `null` triggers a
     * full pull (e.g. first launch, or a fresh install).
     */
    suspend fun latestUpdatedAt(context: Context): String? =
        database(context).syncStateDao().cursor()

    /** Applies a cursor-bounded server page. Tombstones remove metadata,
     * pending pushes, private files, and semantic vectors before cursor
     * advancement, so interrupted syncs safely replay the same page. */
    suspend fun applySync(
        context: Context,
        memos: List<SyncMemoPayload>,
        deletions: List<String>,
        cursor: String?
    ) {
        deletions.forEach { id -> File(File(context.filesDir, "AryaMemos"), id).deleteRecursively() }

        val db = database(context)
        db.withTransaction {
            val dao = db.localMemoDao()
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
                        embeddingVersion = null,
                        syncState = "synced",
                        pendingMethod = null,
                        pendingPath = null,
                        pendingParams = null,
                        lastSyncError = null
                    )
                )
            }
            deletions.forEach { dao.delete(it) }
            cursor?.let { db.syncStateDao().upsert(SyncStateRecord("cursor", it)) }
        }
        deletions.forEach { LocalSemanticSearch.delete(it) }
    }

    /** Compatibility helper for callers/tests that only apply upserts. */
    suspend fun applyPull(context: Context, memos: List<SyncMemoPayload>) {
        applySync(context, memos, emptyList(), memos.maxOfOrNull { it.updatedAt })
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
        fun string(name: String) = (params[name] as? ParamValue.Str)?.value
        val tags = (params["memo[tags][]"] as? ParamValue.Arr)?.value
        dao.upsert(
            existing.copy(
                title = string("memo[title]") ?: existing.title,
                category = string("memo[category]") ?: existing.category,
                summary = string("memo[summary]") ?: existing.summary,
                privacyMode = string("memo[privacy_mode]") ?: existing.privacyMode,
                contentType = string("memo[content_type]") ?: existing.contentType,
                tags = tags?.let { Json.encodeToString(it) } ?: existing.tags,
                embeddingVersion = null,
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
