import Foundation
import SQLiteVec

actor LocalVectorStore {
    static let dimension = 384
    private static var instance: LocalVectorStore?

    static func shared() async throws -> LocalVectorStore {
        if let instance { return instance }
        try SQLiteVec.initialize()
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("AryaMemos", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try LocalVectorStore(path: directory.appendingPathComponent("local-vectors.sqlite").path)
        try await store.prepare()
        instance = store
        return store
    }

    private let database: SQLiteVec.Database

    private init(path: String) throws {
        database = try SQLiteVec.Database(.uri(path))
    }

    private func prepare() async throws {
        try await database.execute("CREATE TABLE IF NOT EXISTS vector_ids (rowid INTEGER PRIMARY KEY, memo_id TEXT NOT NULL UNIQUE)")
        try await database.execute("CREATE VIRTUAL TABLE IF NOT EXISTS memo_vectors USING vec0(embedding float[384] distance_metric=cosine)")
    }

    func upsert(memoId: String, vector: [Float]) async throws {
        guard vector.count == Self.dimension else { throw LocalVectorError.invalidDimension }
        let rows = try await database.query("SELECT rowid FROM vector_ids WHERE memo_id = ?", params: [memoId])
        let rowId: Int
        if let existing = rows.first?["rowid"] as? Int {
            rowId = existing
            try await database.execute("DELETE FROM memo_vectors WHERE rowid = ?", params: [rowId])
        } else {
            try await database.execute("INSERT INTO vector_ids(memo_id) VALUES (?)", params: [memoId])
            rowId = await database.lastInsertRowId
        }
        try await database.execute("INSERT INTO memo_vectors(rowid, embedding) VALUES (?, ?)", params: [rowId, vector])
    }

    func search(vector: [Float], limit: Int = 20) async throws -> [String] {
        guard vector.count == Self.dimension else { throw LocalVectorError.invalidDimension }
        let safeLimit = max(1, min(limit, 100))
        let rows = try await database.query(
            """
            SELECT ids.memo_id, vectors.distance
            FROM (SELECT rowid, distance FROM memo_vectors WHERE embedding MATCH ? AND k = ?) AS vectors
            JOIN vector_ids AS ids ON ids.rowid = vectors.rowid
            ORDER BY vectors.distance
            """,
            params: [vector, safeLimit]
        )
        return rows.compactMap { $0["memo_id"] as? String }
    }

    func delete(memoId: String) async throws {
        let rows = try await database.query("SELECT rowid FROM vector_ids WHERE memo_id = ?", params: [memoId])
        guard let rowId = rows.first?["rowid"] as? Int else { return }
        try await database.execute("DELETE FROM memo_vectors WHERE rowid = ?", params: [rowId])
        try await database.execute("DELETE FROM vector_ids WHERE rowid = ?", params: [rowId])
    }

    func deleteAll() async throws {
        try await database.execute("DELETE FROM memo_vectors")
        try await database.execute("DELETE FROM vector_ids")
    }
}

enum LocalVectorError: Error { case invalidDimension }
