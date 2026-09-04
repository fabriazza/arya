package dev.arya.arya.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dev.arya.semanticsearch.SemanticNative
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class SemanticSearchStorageTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun sqliteVecRanksAndDeletesSyntheticVectors() {
        val db = File(context.filesDir, "local-vectors.sqlite")
        assertTrue(SemanticNative.openStore(db.absolutePath))
        SemanticNative.clear()
        val first = UUID.randomUUID().toString()
        val second = UUID.randomUUID().toString()
        val x = FloatArray(384).also { it[0] = 1f }
        val y = FloatArray(384).also { it[1] = 1f }
        SemanticNative.upsert(first, x)
        SemanticNative.upsert(second, y)
        assertEquals(first, SemanticNative.search(x, 20).first())
        SemanticNative.delete(first)
        assertFalse(SemanticNative.search(x, 20).contains(first))
        SemanticNative.clear()
    }

    @Test
    fun multilingualE5RanksItalianTravelMemo() = runBlocking {
        val travelId = UUID.randomUUID().toString()
        val cookingId = UUID.randomUUID().toString()
        LocalMemoStorage.applyPull(context, listOf(
            SyncMemoPayload(travelId, "Weekend a Firenze", "Travel", listOf("italia"), "Musei e ristoranti in Toscana", "local", "text", "pending", "2026-01-01T00:00:00Z", "2026-01-01T00:00:01Z"),
            SyncMemoPayload(cookingId, "Pane fatto in casa", "Recipe", listOf("cucina"), "Ricetta con farina e lievito", "local", "text", "pending", "2026-01-01T00:00:00Z", "2026-01-01T00:00:02Z")
        ))
        LocalMemoStorage.saveSearchText(context, travelId, "Visitare Firenze, gli Uffizi e le colline toscane")
        LocalMemoStorage.saveSearchText(context, cookingId, "Impastare farina acqua e lievito")

        val hits = LocalSemanticSearch.search(context, "Quali destinazioni di viaggio ho salvato?")
        assertTrue(hits.take(3).any { it.id == travelId })
        assertEquals(384, SemanticNative.embed("query: viaggio in Italia").size)
    }

    @Test
    fun offlineQueueHydratesSearchableMetadata() = runBlocking {
        val id = UUID.randomUUID().toString()
        LocalMemoStorage.queueChange(context, "POST", "/memos", mapOf(
            "memo[id]" to ParamValue.Str(id), "memo[title]" to ParamValue.Str("Offline trip"),
            "memo[privacy_mode]" to ParamValue.Str("local"), "memo[content_type]" to ParamValue.Str("text"),
            "memo[tags][]" to ParamValue.Arr(listOf("travel"))
        ))
        val record = LocalMemoStorage.localRecords(context, listOf(id)).first()
        assertEquals("Offline trip", record.title)
        assertEquals("local", record.privacyMode)
        assertEquals("[\"travel\"]", record.tags)
    }

    @Test
    fun searchTextStaysLocalAndInvalidatesVersion() = runBlocking {
        val id = UUID.randomUUID().toString()
        LocalMemoStorage.applyPull(context, listOf(SyncMemoPayload(
            id, "Viaggio", "Travel", listOf("italia"), "Firenze",
            "local", "voice", "pending", "2026-01-01T00:00:00Z", "2026-01-01T00:00:00Z"
        )))
        LocalMemoStorage.markEmbeddingVersion(context, id, LocalSemanticSearch.VERSION)
        LocalMemoStorage.saveSearchText(context, id, "Transcript: viaggio a Firenze")
        val record = LocalMemoStorage.localRecords(context, listOf(id)).first()
        assertEquals("Transcript: viaggio a Firenze", record.searchText)
        assertNull(record.embeddingVersion)
    }
}
