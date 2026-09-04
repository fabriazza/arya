package dev.arya.arya.ondevice

import android.content.Context
import dev.arya.semanticsearch.SemanticNative
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File

@Serializable
data class LocalSearchResult(
    val id: String,
    val title: String,
    val category: String?,
    val summary: String?,
    val tags: List<String>,
    @SerialName("content_type") val contentType: String?,
    @SerialName("privacy_mode") val privacyMode: String = "local",
    @SerialName("created_at") val createdAt: String?,
    val url: String
)

object LocalSemanticSearch {
    const val VERSION = "multilingual-e5-small-q8_0:v1"
    private const val MODEL_URL = "https://huggingface.co/TwinSunsLLC/multilingual-e5-small-gguf/resolve/main/multilingual-e5-small-q8_0.gguf"
    private const val MODEL_SHA256 = "e011debc1208e31bf7b6aebee2d9fc8bd2ca11694a77ed66ac9d0c9d0a877c93"
    private val mutex = Mutex()
    private var initialized = false

    suspend fun search(context: Context, query: String, limit: Int = 20): List<LocalSearchResult> = withContext(Dispatchers.IO) {
        mutex.withLock {
            ensureInitialized(context)
            refreshStale(context)
            val ids = SemanticNative.search(embed("query: $query"), limit).toList()
            LocalMemoStorage.localRecords(context, ids).map(::result)
        }
    }

    suspend fun deleteModel(context: Context) = withContext(Dispatchers.IO) {
        mutex.withLock {
            if (initialized) {
                SemanticNative.clear()
                SemanticNative.unloadModel()
            }
            modelFile(context).delete()
            initialized = false
            LocalMemoStorage.invalidateEmbeddingVersions(context)
        }
    }

    suspend fun delete(memoId: String) = withContext(Dispatchers.IO) {
        mutex.withLock { if (initialized) SemanticNative.delete(memoId) }
    }

    private suspend fun refreshStale(context: Context) {
        LocalMemoStorage.localRecords(context).filter { it.embeddingVersion != VERSION }.forEach { record ->
            val text = passage(record)
            if (text.isBlank()) SemanticNative.delete(record.id)
            else SemanticNative.upsert(record.id, embed("passage: $text"))
            LocalMemoStorage.markEmbeddingVersion(context, record.id, VERSION)
        }
    }

    private fun ensureInitialized(context: Context) {
        if (initialized) return
        val model = modelFile(context)
        ModelDownloader.ensureDownloaded(MODEL_URL, model, MODEL_SHA256)
        check(SemanticNative.loadModel(model.absolutePath)) { "Could not load embedding model" }
        val db = File(context.filesDir, "local-vectors.sqlite")
        check(SemanticNative.openStore(db.absolutePath)) { "Could not open local vector store" }
        initialized = true
    }

    private fun embed(text: String): FloatArray {
        val vector = SemanticNative.embed(text)
        check(vector.size == 384) { "Expected 384-dimensional embedding" }
        return vector
    }

    private fun modelFile(context: Context) = File(ModelDownloader.modelsDir(context), "multilingual-e5-small-q8_0.gguf")

    private fun passage(record: LocalMemoRecord): String {
        val tags = try { Json.decodeFromString<List<String>>(record.tags) } catch (_: Exception) { emptyList() }
        val metadata = try { org.json.JSONObject(record.metadata) } catch (_: Exception) { org.json.JSONObject() }
        val images = metadata.optJSONArray("images") ?: org.json.JSONArray()
        val descriptions = (0 until images.length()).mapNotNull { images.optJSONObject(it)?.optString("description") }.filter(String::isNotBlank)
        return listOfNotNull(record.title, record.category, record.summary, tags.joinToString(" "), record.searchText, descriptions.joinToString(" "))
            .map(String::trim).filter(String::isNotEmpty).joinToString("\n")
    }

    private fun result(record: LocalMemoRecord) = LocalSearchResult(
        id = record.id, title = record.title?.takeIf(String::isNotBlank) ?: "Untitled",
        category = record.category, summary = record.summary,
        tags = try { Json.decodeFromString<List<String>>(record.tags) } catch (_: Exception) { emptyList() },
        contentType = record.contentType, createdAt = record.createdAt, url = "/memos/${record.id}"
    )
}
