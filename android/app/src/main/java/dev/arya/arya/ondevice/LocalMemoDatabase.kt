package dev.arya.arya.ondevice

import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.RoomDatabase
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerialName
import kotlinx.serialization.InternalSerializationApi
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildSerialDescriptor
import kotlinx.serialization.descriptors.SerialKind
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonPrimitive

/**
 * Phase 5 on-device SQLite index + sync bookkeeping (see PLAN.md Phase 5) -
 * mirrors iOS's `LocalMemoStorage.swift` GRDB additions, using Room instead
 * of GRDB. Room's stock SQLite driver is sufficient here because
 * sqlite-vec/extension-loading is deferred whole-cloth to Phase 8
 * (PLAN.md decision 5) - `embedding` below is an inert placeholder column.
 */
@Entity(tableName = "local_memos")
data class LocalMemoRecord(
    @PrimaryKey val id: String,
    val title: String?,
    val category: String?,
    val summary: String?,
    val tags: String,
    val privacyMode: String?,
    val contentType: String?,
    val processingStatus: String?,
    val textFilePath: String?,
    val audioFilePath: String?,
    val imageFilePaths: String,
    val documentFilePaths: String,
    val linkUrls: String,
    val metadata: String,
    // Inert this phase - no extension is loaded, nothing ever writes to
    // this column yet. See PLAN.md decision 5: sqlite-vec itself (not just
    // its usage) is deferred whole-cloth to Phase 8.
    val embedding: ByteArray?,
    val searchText: String?,
    val embeddingVersion: String?,
    val createdAt: String?,
    val updatedAt: String?,
    // "synced" (mirrors server state, nothing to push) or "pending" (a
    // queued create/update - see LocalMemoStorage.queueChange - waiting to
    // be replayed by bridge--sync).
    val syncState: String,
    val pendingMethod: String?,
    val pendingPath: String?,
    val pendingParams: String?,
    val lastSyncError: String?
) {
    companion object {
        fun empty(id: String): LocalMemoRecord = LocalMemoRecord(
            id = id, title = null, category = null, summary = null, tags = "[]",
            privacyMode = null, contentType = null, processingStatus = null,
            textFilePath = null, audioFilePath = null, imageFilePaths = "[]",
            documentFilePaths = "[]", linkUrls = "[]", metadata = "{}", embedding = null,
            searchText = null, embeddingVersion = null,
            createdAt = null, updatedAt = null, syncState = "synced",
            pendingMethod = null, pendingPath = null, pendingParams = null, lastSyncError = null
        )
    }
}

@Entity(tableName = "sync_state")
data class SyncStateRecord(
    @PrimaryKey val key: String,
    val value: String
)

@Dao
interface SyncStateDao {
    @Query("SELECT value FROM sync_state WHERE `key` = 'cursor'")
    suspend fun cursor(): String?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(record: SyncStateRecord)
}

@Dao
interface LocalMemoDao {
    @Query("SELECT * FROM local_memos WHERE id = :id")
    suspend fun find(id: String): LocalMemoRecord?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(record: LocalMemoRecord)

    @Query("SELECT COALESCE(MAX(updatedAt), '') FROM local_memos")
    suspend fun latestUpdatedAtRaw(): String

    @Query("SELECT * FROM local_memos WHERE syncState = 'pending'")
    suspend fun pending(): List<LocalMemoRecord>

    @Query("SELECT * FROM local_memos WHERE privacyMode = 'local'")
    suspend fun localRecords(): List<LocalMemoRecord>

    @Query("SELECT * FROM local_memos WHERE id IN (:ids)")
    suspend fun findAll(ids: List<String>): List<LocalMemoRecord>

    @Query("UPDATE local_memos SET embeddingVersion = NULL WHERE privacyMode = 'local'")
    suspend fun invalidateEmbeddingVersions()

    // Phase 7: removes a memo's manifest row after a confirmed transfer
    // finalization - see `LocalMemoStorage.clearManifest`.
    @Query("DELETE FROM local_memos WHERE id = :id")
    suspend fun delete(id: String)
}

@Database(entities = [ LocalMemoRecord::class, SyncStateRecord::class ], version = 3, exportSchema = false)
abstract class LocalMemoDatabase : RoomDatabase() {
    abstract fun localMemoDao(): LocalMemoDao
    abstract fun syncStateDao(): SyncStateDao
}

/**
 * One row of `bridge--sync`'s `applyPull` payload - matches
 * app/views/memos/sync.json.jbuilder field-for-field (snake_case keys:
 * the JS side passes the Rails JSON straight through unmodified, see
 * sync_controller.js's `runSync`). Deliberately metadata-only (PLAN.md
 * decision 3) - no `text_content`, no attachment URLs.
 */
@Serializable
data class SyncMemoPayload(
    val id: String,
    val title: String? = null,
    val category: String? = null,
    val tags: List<String> = emptyList(),
    val summary: String? = null,
    @SerialName("privacy_mode") val privacyMode: String,
    @SerialName("content_type") val contentType: String,
    @SerialName("processing_status") val processingStatus: String,
    @SerialName("created_at") val createdAt: String,
    @SerialName("updated_at") val updatedAt: String
)

/**
 * A single flat form-param value as sent by sync_controller.js's
 * `formParams`/`toBody` (a plain string, or an array for repeated keys
 * like `memo[tags][]`). Kotlin equivalent of iOS's `ParamValue` enum.
 */
@Serializable(with = ParamValueSerializer::class)
sealed class ParamValue {
    data class Str(val value: String) : ParamValue()
    data class Arr(val value: List<String>) : ParamValue()
}

object ParamValueSerializer : KSerializer<ParamValue> {
    @OptIn(InternalSerializationApi::class)
    override val descriptor: SerialDescriptor = buildSerialDescriptor("ParamValue", SerialKind.CONTEXTUAL)

    override fun serialize(encoder: Encoder, value: ParamValue) {
        val jsonEncoder = encoder as? JsonEncoder ?: error("ParamValue can only be serialized as JSON")
        val element: JsonElement = when (value) {
            is ParamValue.Str -> JsonPrimitive(value.value)
            is ParamValue.Arr -> JsonArray(value.value.map { JsonPrimitive(it) })
        }
        jsonEncoder.encodeJsonElement(element)
    }

    override fun deserialize(decoder: Decoder): ParamValue {
        val jsonDecoder = decoder as? JsonDecoder ?: error("ParamValue can only be deserialized from JSON")
        return when (val element = jsonDecoder.decodeJsonElement()) {
            is JsonArray -> ParamValue.Arr(element.map { it.jsonPrimitive.content })
            else -> ParamValue.Str(element.jsonPrimitive.content)
        }
    }
}

/**
 * A queued create/update, ready to be replayed by the web side (see
 * sync_controller.js's `replay`).
 */
data class PendingChange(
    val id: String,
    val method: String,
    val path: String,
    val params: Map<String, ParamValue>
)
