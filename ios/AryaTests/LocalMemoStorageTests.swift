import XCTest
import GRDB
@testable import Arya

/// Exercises the Phase 5 on-device SQLite index/sync layer
/// (`LocalMemoStorage`'s DB additions - see PLAN.md Phase 5) directly,
/// without needing a mic/camera or a running Rails server: all four
/// entry points `SyncComponent` calls (`applyPull`, `pendingChanges`,
/// `queueChange`, `markPushResult`) are plain SQLite reads/writes.
///
/// NOTE: unlike the other wrapper tests, this doesn't use an isolated
/// in-memory database - `LocalMemoStorage.dbQueue` is a single lazily-
/// initialized file-backed queue (shared with the real app, by design, so
/// `SyncComponent` and this test exercise the exact same storage). Each
/// test uses its own fresh UUID and only asserts about the row(s) it
/// created, so tests don't interfere with each other or with data left
/// over from a previous run/session.
final class LocalMemoStorageTests: XCTestCase {
    func testApplyPullInsertsAndAdvancesLatestUpdatedAt() throws {
        let id = UUID().uuidString
        // Deliberately a far-future timestamp so this is guaranteed to be
        // the new max regardless of what other tests/runs left behind.
        let updatedAt = "2999-01-01T00:00:00Z"

        LocalMemoStorage.applyPull([
            SyncMemoPayload(
                id: id, title: "Pulled title", category: "Idea", tags: [ "a", "b" ],
                summary: "A summary", privacyMode: "local", contentType: "text",
                processingStatus: "pending", createdAt: "2024-01-01T00:00:00Z", updatedAt: updatedAt
            )
        ])

        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }

        XCTAssertEqual(record?.title, "Pulled title")
        XCTAssertEqual(record?.category, "Idea")
        XCTAssertEqual(record?.tags, "[\"a\",\"b\"]")
        XCTAssertEqual(record?.privacyMode, "local")
        XCTAssertEqual(record?.syncState, "synced")
        XCTAssertEqual(LocalMemoStorage.latestUpdatedAt(), updatedAt)
    }

    func testApplySyncDeletesManifestPendingChangeAndAdvancesCursor() throws {
        let id = UUID().uuidString
        let file = LocalMemoStorage.attachmentURL(memoId: id, kind: "image", fileExtension: "jpg")
        try Data([1]).write(to: file)
        LocalMemoStorage.registerAttachment(memoId: id, url: file, kind: "image")
        LocalMemoStorage.queueChange(
            method: "PATCH", path: "/memos/\(id)",
            params: [ "memo[id]": .string(id), "memo[title]": .string("pending") ]
        )

        LocalMemoStorage.applySync([], deletions: [id], cursor: "3999-01-01T00:00:00Z")

        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(LocalMemoStorage.pendingChanges().contains { $0.id == id })
        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }
        XCTAssertNil(record)
        XCTAssertEqual(LocalMemoStorage.latestUpdatedAt(), "3999-01-01T00:00:00Z")
    }

    func testQueueChangeAppearsInPendingChanges() throws {
        let id = UUID().uuidString
        let params: [String: ParamValue] = [
            "memo[id]": .string(id),
            "memo[title]": .string("Offline memo"),
            "memo[tags][]": .array([ "one", "two" ])
        ]

        LocalMemoStorage.queueChange(method: "POST", path: "/memos", params: params)

        let change = LocalMemoStorage.pendingChanges().first { $0.id == id }
        XCTAssertNotNil(change)
        XCTAssertEqual(change?.method, "POST")
        XCTAssertEqual(change?.path, "/memos")
        XCTAssertEqual(change?.params["memo[title]"], .string("Offline memo"))
        XCTAssertEqual(change?.params["memo[tags][]"], .array([ "one", "two" ]))
    }

    func testMarkPushResultSuccessClearsPendingState() throws {
        let id = UUID().uuidString
        LocalMemoStorage.queueChange(
            method: "POST", path: "/memos", params: [ "memo[id]": .string(id) ]
        )
        XCTAssertTrue(LocalMemoStorage.pendingChanges().contains { $0.id == id })

        LocalMemoStorage.markPushResult(id: id, success: true)

        XCTAssertFalse(LocalMemoStorage.pendingChanges().contains { $0.id == id })
        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }
        XCTAssertEqual(record?.syncState, "synced")
        XCTAssertNil(record?.pendingParams)
        XCTAssertNil(record?.lastSyncError)
    }

    func testMarkPushResultFailureKeepsChangePending() throws {
        let id = UUID().uuidString
        LocalMemoStorage.queueChange(
            method: "POST", path: "/memos", params: [ "memo[id]": .string(id) ]
        )

        LocalMemoStorage.markPushResult(id: id, success: false)

        XCTAssertTrue(LocalMemoStorage.pendingChanges().contains { $0.id == id })
        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }
        XCTAssertEqual(record?.syncState, "pending")
        XCTAssertNotNil(record?.lastSyncError)
    }

    func testApplyPullClearsPendingStateForAMatchingQueuedId() throws {
        let id = UUID().uuidString
        LocalMemoStorage.queueChange(
            method: "POST", path: "/memos", params: [ "memo[id]": .string(id) ]
        )
        XCTAssertTrue(LocalMemoStorage.pendingChanges().contains { $0.id == id })

        // The server has now confirmed the create - the next pull includes
        // this id, which should settle the queued row even though it was
        // never explicitly pushed via markPushResult.
        LocalMemoStorage.applyPull([
            SyncMemoPayload(
                id: id, title: "Now on the server", category: nil, tags: [],
                summary: nil, privacyMode: "local", contentType: "text",
                processingStatus: "pending", createdAt: "2024-01-01T00:00:00Z",
                updatedAt: "2024-01-01T00:00:00Z"
            )
        ])

        XCTAssertFalse(LocalMemoStorage.pendingChanges().contains { $0.id == id })
        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }
        XCTAssertEqual(record?.syncState, "synced")
        XCTAssertEqual(record?.title, "Now on the server")
    }

    // MARK: - Phase 7: local content manifest

    func testWriteTextPersistsAndIsReadableVerbatim() throws {
        let id = UUID().uuidString

        LocalMemoStorage.writeText(memoId: id, text: "typed memo text")

        XCTAssertEqual(LocalMemoStorage.localText(memoId: id), "typed memo text")
        XCTAssertEqual(LocalMemoStorage.contentManifest(memoId: id).text, "typed memo text")
    }

    func testRegisterAttachmentAccumulatesCollisionSafePaths() throws {
        let id = UUID().uuidString
        let first = LocalMemoStorage.attachmentURL(memoId: id, kind: "image", fileExtension: "jpg")
        try Data([1]).write(to: first)
        let second = LocalMemoStorage.attachmentURL(memoId: id, kind: "image", fileExtension: "jpg")
        try Data([2]).write(to: second)
        XCTAssertNotEqual(first.path, second.path)

        LocalMemoStorage.registerAttachment(memoId: id, url: first, kind: "image")
        LocalMemoStorage.registerAttachment(memoId: id, url: second, kind: "image")

        let manifest = LocalMemoStorage.contentManifest(memoId: id)
        XCTAssertEqual(manifest.imagePaths, [ first.path, second.path ])
    }

    func testRegisterLinksDedupesByUrlAndIsReadableForPreview() throws {
        let id = UUID().uuidString

        LocalMemoStorage.registerLinks(memoId: id, entries: [ (url: "https://example.com", title: "Example", description: "A site") ])
        LocalMemoStorage.registerLinks(memoId: id, entries: [ (url: "https://example.com", title: "Example", description: "A site") ])
        LocalMemoStorage.registerLinks(memoId: id, entries: [ (url: "https://other.example", title: "Other", description: "") ])

        let links = LocalMemoStorage.localLinks(memoId: id)
        XCTAssertEqual(links, [ "https://example.com", "https://other.example" ])
        XCTAssertEqual(LocalMemoStorage.contentManifest(memoId: id).linkUrls, links)
    }

    func testReplaceContentOverwritesManifestForCloudToLocalPromotion() throws {
        let id = UUID().uuidString
        LocalMemoStorage.registerLinks(memoId: id, entries: [ (url: "https://stale.example", title: "", description: "") ])

        LocalMemoStorage.replaceContent(
            memoId: id, text: "cloud text", linkUrls: [ "https://fresh.example" ], audioPath: "/tmp/audio.m4a",
            imagePaths: [ "/tmp/image.jpg" ], documentPaths: [],
            metadataImages: [ [ "description": "a cat" ] ], metadataLinks: []
        )

        let manifest = LocalMemoStorage.contentManifest(memoId: id)
        XCTAssertEqual(manifest.text, "cloud text")
        XCTAssertEqual(manifest.linkUrls, [ "https://fresh.example" ])
        XCTAssertEqual(manifest.audioPath, "/tmp/audio.m4a")
        XCTAssertEqual(manifest.imagePaths, [ "/tmp/image.jpg" ])
        XCTAssertEqual(manifest.imageDescriptions, [ "a cat" ])
    }

    func testClearManifestRemovesFilesAndRow() throws {
        let id = UUID().uuidString
        let file = LocalMemoStorage.attachmentURL(memoId: id, kind: "image", fileExtension: "jpg")
        try Data([1]).write(to: file)
        LocalMemoStorage.registerAttachment(memoId: id, url: file, kind: "image")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        LocalMemoStorage.clearManifest(memoId: id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(LocalMemoStorage.contentManifest(memoId: id).imagePaths.isEmpty)
        let record = try LocalMemoStorage.dbQueue.read { db in
            try LocalMemoRecord.fetchOne(db, key: id)
        }
        XCTAssertNil(record)
    }
}
