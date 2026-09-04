import Foundation
import GRDB

/// Sandbox file layout for local ("Full Privacy") mode content - keyed by
/// the memo's uuid (generated server-side up front and threaded through as
/// a hidden `memo[id]` field / bridge message `memoId`, see PLAN.md "Local
/// content & sequencing"). Raw content written here is NEVER uploaded -
/// only the derived metadata (title/category/tags/summary) produced by
/// LlmWrapper leaves the device, via the normal Rails form submit.
///
/// Phase 5 (see PLAN.md Phase 5) adds the on-device SQLite index + sync
/// bookkeeping below, alongside the Phase 4 file-path helpers.
enum LocalMemoStorage {
    private static var rootDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("AryaMemos", isDirectory: true)
    }

    private static func memoDirectory(memoId: String) -> URL {
        let directory = rootDirectory.appendingPathComponent(memoId, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func audioURL(memoId: String) -> URL {
        memoDirectory(memoId: memoId).appendingPathComponent("audio.m4a")
    }

    static func imageURL(memoId: String, extension fileExtension: String = "jpg") -> URL {
        memoDirectory(memoId: memoId).appendingPathComponent("image.\(fileExtension)")
    }

    static func documentURL(memoId: String, extension fileExtension: String = "pdf") -> URL {
        memoDirectory(memoId: memoId).appendingPathComponent("document.\(fileExtension)")
    }

    // Collision-safe paths for Phase 7 multi-attachment manifests.
    static func attachmentURL(memoId: String, kind: String, fileExtension: String) -> URL {
        memoDirectory(memoId: memoId).appendingPathComponent("\(kind)-\(UUID().uuidString).\(fileExtension)")
    }

    static func textURL(memoId: String) -> URL { memoDirectory(memoId: memoId).appendingPathComponent("text.txt") }

    static func writeText(memoId: String, text: String) {
        let url = textURL(memoId: memoId)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        updateManifest(memoId: memoId) { $0.textFilePath = url.path }
    }

    static func registerAudio(memoId: String, url: URL) { updateManifest(memoId: memoId) { $0.audioFilePath = url.path } }
    static func registerAttachment(memoId: String, url: URL, kind: String) {
        updateManifest(memoId: memoId) { record in
            var paths = (try? JSONDecoder().decode([String].self, from: Data((kind == "image" ? record.imageFilePaths : record.documentFilePaths).utf8))) ?? []
            paths.append(url.path)
            let json = String(data: (try? JSONEncoder().encode(paths)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
            if kind == "image" { record.imageFilePaths = json } else { record.documentFilePaths = json }
        }
    }
    static func updateManifest(memoId: String, _ change: (inout LocalMemoRecord) -> Void) {
        try? dbQueue.write { db in
            var record = (try LocalMemoRecord.fetchOne(db, key: memoId)) ?? LocalMemoRecord.empty(id: memoId)
            change(&record); try record.save(db)
        }
    }
    static func localText(memoId: String) -> String { (try? String(contentsOf: textURL(memoId: memoId))) ?? "" }
    /// Overwrites (not appends) a memo's manifest with cloud-authoritative
    /// content just downloaded/staged by `PrivacyTransitionComponent`'s
    /// Cloud -> Local flow - cloud is the source of truth at that point, so
    /// unlike `registerAttachment`/`registerLinks` (which accumulate
    /// on-device captures), this replaces every content field outright.
    /// `imagePaths`/`documentPaths`/`audioPath` must already point at their
    /// final (already-moved-into-place) sandbox locations.
    static func replaceContent(
        memoId: String, text: String?, linkUrls: [String], audioPath: String?,
        imagePaths: [String], documentPaths: [String],
        metadataImages: [[String: String]], metadataLinks: [[String: String]]
    ) {
        var textPath: String?
        if let text, !text.isEmpty {
            let url = textURL(memoId: memoId)
            try? text.write(to: url, atomically: true, encoding: .utf8)
            textPath = url.path
        }

        updateManifest(memoId: memoId) { record in
            record.textFilePath = textPath
            record.searchText = text
            record.embeddingVersion = nil
            record.audioFilePath = audioPath
            record.imageFilePaths = Self.jsonArray(imagePaths)
            record.documentFilePaths = Self.jsonArray(documentPaths)
            record.linkUrls = Self.jsonArray(linkUrls)

            var metadata: [String: Any] = [:]
            if !metadataImages.isEmpty { metadata["images"] = metadataImages }
            if !metadataLinks.isEmpty { metadata["links"] = metadataLinks }
            record.metadata = (try? JSONSerialization.data(withJSONObject: metadata))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        }
    }

    private static func jsonArray(_ values: [String]) -> String {
        (try? JSONEncoder().encode(values)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    static func localPath(memoId: String, kind: String, index: Int) -> String? {
        guard let record = try? dbQueue.read({ try LocalMemoRecord.fetchOne($0, key: memoId) }) else { return nil }
        if kind == "audio" { return record.audioFilePath }
        let json = kind == "image" ? record.imageFilePaths : record.documentFilePaths
        guard let paths = (try? JSONDecoder().decode([String].self, from: Data(json.utf8))), paths.indices.contains(index) else { return nil }
        return paths[index]
    }

    // Phase 7: raw link URLs (+ fetched title/description, mirrored into
    // `metadata["links"]`) have no separate file and no cloud job that can
    // regenerate them later, so - like typed text - they must be persisted
    // verbatim into the manifest as soon as `bridge--local_link_fetcher`
    // fetches them (see plans/phase7.md, architecture mapping §5).
    static func registerLinks(memoId: String, entries: [(url: String, title: String, description: String)]) {
        guard !entries.isEmpty else { return }

        updateManifest(memoId: memoId) { record in
            var urls = (try? JSONDecoder().decode([String].self, from: Data(record.linkUrls.utf8))) ?? []
            for entry in entries where !urls.contains(entry.url) { urls.append(entry.url) }
            record.linkUrls = (try? JSONEncoder().encode(urls)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"

            var metadata = (try? JSONSerialization.jsonObject(with: Data(record.metadata.utf8))) as? [String: Any] ?? [:]
            var links = metadata["links"] as? [[String: Any]] ?? []
            for entry in entries where !links.contains(where: { ($0["url"] as? String) == entry.url }) {
                links.append([ "url": entry.url, "title": entry.title, "description": entry.description ])
            }
            metadata["links"] = links
            if let data = try? JSONSerialization.data(withJSONObject: metadata), let json = String(data: data, encoding: .utf8) {
                record.metadata = json
            }
        }
    }

    static func localLinks(memoId: String) -> [String] {
        guard let record = try? dbQueue.read({ try LocalMemoRecord.fetchOne($0, key: memoId) }) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: Data(record.linkUrls.utf8))) ?? []
    }

    // Phase 7: everything a Local -> Cloud transfer needs to upload, read
    // once as a snapshot immediately before building the multipart request
    // (see `PrivacyTransitionComponent`).
    struct ContentManifest {
        let text: String?
        let linkUrls: [String]
        let audioPath: String?
        let imagePaths: [String]
        let documentPaths: [String]
        let imageDescriptions: [String]
    }

    static func contentManifest(memoId: String) -> ContentManifest {
        let record = try? dbQueue.read { db in try LocalMemoRecord.fetchOne(db, key: memoId) }
        let flattened = record.flatMap { $0 }
        let imagePaths = flattened.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.imageFilePaths.utf8)) } ?? []
        let documentPaths = flattened.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.documentFilePaths.utf8)) } ?? []
        let linkUrls = flattened.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.linkUrls.utf8)) } ?? []
        let metadata = flattened.flatMap { (try? JSONSerialization.jsonObject(with: Data($0.metadata.utf8))) as? [String: Any] } ?? [:]
        let images = metadata["images"] as? [[String: Any]] ?? []
        let descriptions = images.compactMap { $0["description"] as? String }.filter { !$0.isEmpty }
        let text = flattened?.textFilePath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }

        return ContentManifest(
            text: text, linkUrls: linkUrls, audioPath: flattened?.audioFilePath,
            imagePaths: imagePaths, documentPaths: documentPaths, imageDescriptions: descriptions
        )
    }

    /// Deletes a memo's entire sandbox directory (audio/image/document
    /// files, typed-text file) and its SQLite manifest row. Called only
    /// after a native transfer finalization confirmation - see
    /// `PrivacyTransitionComponent`. Never called speculatively/on failure.
    static func clearManifest(memoId: String) {
        try? FileManager.default.removeItem(at: memoDirectory(memoId: memoId))
        try? dbQueue.write { db in
            _ = try LocalMemoRecord.deleteOne(db, key: memoId)
        }
        Task { await LocalSemanticSearch.shared.delete(memoId: memoId) }
    }

    // MARK: - Phase 5: on-device SQLite index + sync

    static let dbQueue: DatabaseQueue = {
        do {
            try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let queue = try DatabaseQueue(path: rootDirectory.appendingPathComponent("local.sqlite").path)
            try migrator.migrate(queue)
            return queue
        } catch {
            fatalError("LocalMemoStorage: failed to open local database: \(error)")
        }
    }()

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("createLocalMemos") { db in
            try db.create(table: "local_memos") { t in
                t.column("id", .text).primaryKey()
                t.column("title", .text)
                t.column("category", .text)
                t.column("summary", .text)
                t.column("tags", .text).notNull().defaults(to: "[]")
                t.column("privacyMode", .text)
                t.column("contentType", .text)
                t.column("processingStatus", .text)
                t.column("textFilePath", .text)
                t.column("audioFilePath", .text)
                t.column("imageFilePaths", .text).notNull().defaults(to: "[]")
                t.column("documentFilePaths", .text).notNull().defaults(to: "[]")
                t.column("linkUrls", .text).notNull().defaults(to: "[]")
                t.column("metadata", .text).notNull().defaults(to: "{}")
                // Inert this phase - no extension is loaded, nothing ever
                // writes to this column yet. See PLAN.md decision 5:
                // sqlite-vec itself (not just its usage) is deferred
                // whole-cloth to Phase 8.
                t.column("embedding", .blob)
                t.column("createdAt", .text)
                t.column("updatedAt", .text)
                // "synced" (mirrors server state, nothing to push) or
                // "pending" (a queued create/update - see queueChange
                // below - waiting to be replayed by bridge--sync).
                t.column("syncState", .text).notNull().defaults(to: "synced")
                t.column("pendingMethod", .text)
                t.column("pendingPath", .text)
                t.column("pendingParams", .text)
                t.column("lastSyncError", .text)
            }
        }
        migrator.registerMigration("addSemanticSearchFields") { db in
            try db.alter(table: "local_memos") { t in
                t.add(column: "searchText", .text)
                t.add(column: "embeddingVersion", .text)
            }
        }
        migrator.registerMigration("addSyncState") { db in
            try db.create(table: "sync_state") { t in
                t.column("key", .text).primaryKey()
                t.column("value", .text).notNull()
            }
        }
        return migrator
    }

    static func saveSearchText(memoId: String, text: String) {
        updateManifest(memoId: memoId) { record in
            record.searchText = text
            record.embeddingVersion = nil
        }
    }

    static func markEmbeddingVersion(memoId: String, version: String) {
        updateManifest(memoId: memoId) { $0.embeddingVersion = version }
    }

    static func invalidateEmbeddingVersions() {
        try? dbQueue.write { db in
            try db.execute(sql: "UPDATE local_memos SET embeddingVersion = NULL WHERE privacyMode = 'local'")
        }
    }

    static func localRecords() -> [LocalMemoRecord] {
        (try? dbQueue.read { db in
            try LocalMemoRecord.filter(Column("privacyMode") == "local").fetchAll(db)
        }) ?? []
    }

    static func localRecords(ids: [String]) -> [LocalMemoRecord] {
        guard !ids.isEmpty else { return [] }
        let records = (try? dbQueue.read { db in
            try LocalMemoRecord.filter(ids.contains(Column("id"))).fetchAll(db)
        }) ?? []
        let byId = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        return ids.compactMap { byId[$0] }
    }

    /// Highest `updated_at` this device has confirmed synced from the
    /// server - used as `bridge--sync`'s `pullState` reply so the next
    /// pull only asks Rails for what's changed since (see
    /// `MemosController#sync`'s `updated_since` param). `nil` triggers a
    /// full pull (e.g. first launch, or a fresh install).
    static func latestUpdatedAt() -> String? {
        try? dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'cursor'")
        }
    }

    /// Applies one cursor-bounded server page. Tombstones remove metadata,
    /// pending pushes, private files, and semantic vectors before cursor
    /// advancement, so interrupted syncs safely replay the same page.
    static func applySync(_ memos: [SyncMemoPayload], deletions: [String], cursor: String?) {
        for id in deletions {
            let directory = rootDirectory.appendingPathComponent(id, isDirectory: true)
            try? FileManager.default.removeItem(at: directory)
        }

        try? dbQueue.write { db in
            for memo in memos {
                var record = (try LocalMemoRecord.fetchOne(db, key: memo.id)) ?? LocalMemoRecord.empty(id: memo.id)
                record.title = memo.title
                record.category = memo.category
                record.summary = memo.summary
                record.tags = LocalMemoRecord.encodeTags(memo.tags)
                record.privacyMode = memo.privacyMode
                record.contentType = memo.contentType
                record.processingStatus = memo.processingStatus
                record.createdAt = memo.createdAt
                record.updatedAt = memo.updatedAt
                record.embeddingVersion = nil
                record.syncState = "synced"
                record.pendingMethod = nil
                record.pendingPath = nil
                record.pendingParams = nil
                record.lastSyncError = nil
                try record.save(db)
            }
            for id in deletions { _ = try LocalMemoRecord.deleteOne(db, key: id) }
            if let cursor {
                try db.execute(
                    sql: "INSERT INTO sync_state (key, value) VALUES ('cursor', ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    arguments: [cursor]
                )
            }
        }
        for id in deletions { Task { await LocalSemanticSearch.shared.delete(memoId: id) } }
    }

    /// Compatibility helper used by storage callers/tests that only upsert.
    static func applyPull(_ memos: [SyncMemoPayload]) {
        applySync(memos, deletions: [], cursor: memos.compactMap(\.updatedAt).max())
    }

    /// Rows queued by `queueChange` (or a previous push attempt that
    /// failed) that still need to reach the server - see
    /// `SyncComponent.handlePendingChanges`.
    static func pendingChanges() -> [PendingChange] {
        let records = (try? dbQueue.read { db in
            try LocalMemoRecord.filter(Column("syncState") == "pending").fetchAll(db)
        }) ?? []

        return records.compactMap { record in
            guard let method = record.pendingMethod, let path = record.pendingPath,
                  let paramsJSON = record.pendingParams,
                  let data = paramsJSON.data(using: .utf8),
                  let params = try? JSONDecoder().decode([String: ParamValue].self, from: data)
            else { return nil }

            return PendingChange(id: record.id, method: method, path: path, params: params)
        }
    }

    /// Records an offline-create (or, generically, any) change that
    /// couldn't reach the server yet - see PLAN.md decision 1
    /// ("additive queue-on-failure") and `sync_controller.js`'s
    /// `queueChange` message. `params` is stored verbatim (as JSON) and
    /// replayed as-is later, so this doesn't need to understand the
    /// memo's fields itself.
    static func queueChange(method: String, path: String, params: [String: ParamValue]) {
        guard let id = memoId(from: params) else { return }

        try? dbQueue.write { db in
            var record = (try LocalMemoRecord.fetchOne(db, key: id)) ?? LocalMemoRecord.empty(id: id)
            if case .string(let value)? = params["memo[title]"] { record.title = value }
            if case .string(let value)? = params["memo[category]"] { record.category = value }
            if case .string(let value)? = params["memo[summary]"] { record.summary = value }
            if case .string(let value)? = params["memo[privacy_mode]"] { record.privacyMode = value }
            if case .string(let value)? = params["memo[content_type]"] { record.contentType = value }
            if case .array(let values)? = params["memo[tags][]"] { record.tags = LocalMemoRecord.encodeTags(values) }
            record.embeddingVersion = nil
            record.syncState = "pending"
            record.pendingMethod = method
            record.pendingPath = path
            record.pendingParams = (try? JSONEncoder().encode(params)).flatMap { String(data: $0, encoding: .utf8) }
            try record.save(db)
        }
    }

    /// Marks a pushed change as settled (success) or leaves it queued for
    /// the next sync pass (failure) - see `SyncComponent.handlePushResult`.
    static func markPushResult(id: String, success: Bool) {
        try? dbQueue.write { db in
            guard var record = try LocalMemoRecord.fetchOne(db, key: id) else { return }

            if success {
                // Real metadata (title/category/etc) for this id arrives on
                // the next pull, once the server confirms it - this just
                // stops it from being replayed again.
                record.syncState = "synced"
                record.pendingMethod = nil
                record.pendingPath = nil
                record.pendingParams = nil
                record.lastSyncError = nil
            } else {
                record.lastSyncError = "push failed, will retry next sync"
            }

            try record.save(db)
        }
    }

    private static func memoId(from params: [String: ParamValue]) -> String? {
        guard case .string(let id)? = params["memo[id]"] else { return nil }
        return id
    }

    /// Phase 6, decision 7: appends an on-device image classification
    /// description to this memo's local `metadata` column - kept
    /// separate from its OCR text (which goes through the normal
    /// sourceText/text_content path instead, same as every other content
    /// type). Ready for Phase 8's local embedding step; this column isn't
    /// part of the sync payload either direction (see PLAN.md Phase 6
    /// decision 7's "Sync scope note") so it never leaves the device.
    /// Creates the `local_memos` row if this memo hasn't been synced/
    /// queued yet (e.g. still on the creation form, before its first
    /// `queueChange`/pull).
    static func appendImageDescription(memoId: String, description: String) {
        guard !description.isEmpty else { return }

        try? dbQueue.write { db in
            var record = (try LocalMemoRecord.fetchOne(db, key: memoId)) ?? LocalMemoRecord.empty(id: memoId)

            var metadata = (try? JSONSerialization.jsonObject(with: Data(record.metadata.utf8))) as? [String: Any] ?? [:]
            var images = metadata["images"] as? [[String: Any]] ?? []
            images.append([ "description": description ])
            metadata["images"] = images

            if let data = try? JSONSerialization.data(withJSONObject: metadata),
               let json = String(data: data, encoding: .utf8) {
                record.metadata = json
                try record.save(db)
            }
        }
    }
}

// MARK: - Wire types (shared with SyncComponent.swift)

/// A single flat form-param value as sent by `sync_controller.js`'s
/// `formParams`/`toBody` (a plain string, or an array for repeated keys
/// like `memo[tags][]`).
enum ParamValue: Codable, Equatable {
    case string(String)
    case array([String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .array(try container.decode([String].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .array(let values): try container.encode(values)
        }
    }
}

/// One row of `bridge--sync`'s `applyPull` payload - matches
/// `app/views/memos/sync.json.jbuilder` field-for-field (snake_case keys:
/// the JS side passes the Rails JSON straight through unmodified, see
/// `sync_controller.js`'s `runSync`). Deliberately metadata-only (PLAN.md
/// decision 3) - no `text_content`, no attachment URLs.
struct SyncMemoPayload: Decodable {
    let id: String
    let title: String?
    let category: String?
    let tags: [String]
    let summary: String?
    let privacyMode: String
    let contentType: String
    let processingStatus: String
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, title, category, tags, summary
        case privacyMode = "privacy_mode"
        case contentType = "content_type"
        case processingStatus = "processing_status"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

/// A queued create/update, ready to be replayed by the web side (see
/// `sync_controller.js`'s `replay`).
struct PendingChange {
    let id: String
    let method: String
    let path: String
    let params: [String: ParamValue]
}

/// GRDB row type for the `local_memos` table.
struct LocalMemoRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "local_memos"

    var id: String
    var title: String?
    var category: String?
    var summary: String?
    var tags: String
    var privacyMode: String?
    var contentType: String?
    var processingStatus: String?
    var textFilePath: String?
    var audioFilePath: String?
    var imageFilePaths: String
    var documentFilePaths: String
    var linkUrls: String
    var metadata: String
    var embedding: Data?
    var searchText: String?
    var embeddingVersion: String?
    var createdAt: String?
    var updatedAt: String?
    var syncState: String
    var pendingMethod: String?
    var pendingPath: String?
    var pendingParams: String?
    var lastSyncError: String?

    static func empty(id: String) -> LocalMemoRecord {
        LocalMemoRecord(
            id: id, title: nil, category: nil, summary: nil, tags: "[]",
            privacyMode: nil, contentType: nil, processingStatus: nil,
            textFilePath: nil, audioFilePath: nil, imageFilePaths: "[]",
            documentFilePaths: "[]", linkUrls: "[]", metadata: "{}", embedding: nil,
            searchText: nil, embeddingVersion: nil,
            createdAt: nil, updatedAt: nil, syncState: "synced",
            pendingMethod: nil, pendingPath: nil, pendingParams: nil, lastSyncError: nil
        )
    }

    static func encodeTags(_ tags: [String]) -> String {
        (try? JSONEncoder().encode(tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}
