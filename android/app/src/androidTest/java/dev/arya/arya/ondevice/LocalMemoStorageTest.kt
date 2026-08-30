package dev.arya.arya.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.util.UUID

/**
 * Exercises the Phase 5 on-device SQLite index/sync layer
 * (`LocalMemoStorage`'s Room additions - see PLAN.md Phase 5) directly,
 * without needing a mic/camera or a running Rails server - mirrors iOS's
 * LocalMemoStorageTests.swift.
 *
 * NOTE: like iOS's test, this doesn't use an isolated in-memory database -
 * `LocalMemoStorage`'s Room database is a single lazily-initialized
 * file-backed instance (shared with the real app, by design, so
 * `SyncComponent` and this test exercise the exact same storage). Each
 * test uses its own fresh UUID and only asserts about the row(s) it
 * created, so tests don't interfere with each other or with data left
 * over from a previous run/session.
 */
@RunWith(AndroidJUnit4::class)
class LocalMemoStorageTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun applyPullInsertsAndAdvancesLatestUpdatedAt() = runBlocking {
        val id = UUID.randomUUID().toString()
        // Deliberately a far-future timestamp so this is guaranteed to be
        // the new max regardless of what other tests/runs left behind.
        val updatedAt = "2999-01-01T00:00:00Z"

        LocalMemoStorage.applyPull(
            context,
            listOf(
                SyncMemoPayload(
                    id = id, title = "Pulled title", category = "Idea", tags = listOf("a", "b"),
                    summary = "A summary", privacyMode = "local", contentType = "text",
                    processingStatus = "pending", createdAt = "2024-01-01T00:00:00Z", updatedAt = updatedAt
                )
            )
        )

        assertEquals(updatedAt, LocalMemoStorage.latestUpdatedAt(context))
    }

    @Test
    fun queueChangeAppearsInPendingChanges() = runBlocking {
        val id = UUID.randomUUID().toString()
        val params = mapOf(
            "memo[id]" to ParamValue.Str(id),
            "memo[title]" to ParamValue.Str("Offline memo"),
            "memo[tags][]" to ParamValue.Arr(listOf("one", "two"))
        )

        LocalMemoStorage.queueChange(context, "POST", "/memos", params)

        val change = LocalMemoStorage.pendingChanges(context).firstOrNull { it.id == id }
        assertNotNull(change)
        assertEquals("POST", change?.method)
        assertEquals("/memos", change?.path)
        assertEquals(ParamValue.Str("Offline memo"), change?.params?.get("memo[title]"))
        assertEquals(ParamValue.Arr(listOf("one", "two")), change?.params?.get("memo[tags][]"))
    }

    @Test
    fun markPushResultSuccessClearsPendingState() = runBlocking {
        val id = UUID.randomUUID().toString()
        LocalMemoStorage.queueChange(context, "POST", "/memos", mapOf("memo[id]" to ParamValue.Str(id)))
        assertTrue(LocalMemoStorage.pendingChanges(context).any { it.id == id })

        LocalMemoStorage.markPushResult(context, id, success = true)

        assertFalse(LocalMemoStorage.pendingChanges(context).any { it.id == id })
    }

    @Test
    fun markPushResultFailureKeepsChangePending() = runBlocking {
        val id = UUID.randomUUID().toString()
        LocalMemoStorage.queueChange(context, "POST", "/memos", mapOf("memo[id]" to ParamValue.Str(id)))

        LocalMemoStorage.markPushResult(context, id, success = false)

        assertTrue(LocalMemoStorage.pendingChanges(context).any { it.id == id })
    }

    @Test
    fun applyPullClearsPendingStateForAMatchingQueuedId() = runBlocking {
        val id = UUID.randomUUID().toString()
        LocalMemoStorage.queueChange(context, "POST", "/memos", mapOf("memo[id]" to ParamValue.Str(id)))
        assertTrue(LocalMemoStorage.pendingChanges(context).any { it.id == id })

        // The server has now confirmed the create - the next pull includes
        // this id, which should settle the queued row even though it was
        // never explicitly pushed via markPushResult.
        LocalMemoStorage.applyPull(
            context,
            listOf(
                SyncMemoPayload(
                    id = id, title = "Now on the server", category = null, tags = emptyList(),
                    summary = null, privacyMode = "local", contentType = "text",
                    processingStatus = "pending", createdAt = "2024-01-01T00:00:00Z",
                    updatedAt = "2024-01-01T00:00:00Z"
                )
            )
        )

        assertFalse(LocalMemoStorage.pendingChanges(context).any { it.id == id })
    }
}
