import Foundation

struct LocalSearchResult: Encodable {
    let id: String
    let title: String
    let category: String?
    let summary: String?
    let tags: [String]
    let contentType: String?
    let privacyMode: String
    let createdAt: String?
    let url: String

    enum CodingKeys: String, CodingKey {
        case id, title, category, summary, tags, url
        case contentType = "content_type"
        case privacyMode = "privacy_mode"
        case createdAt = "created_at"
    }
}

actor LocalSemanticSearch {
    static let shared = LocalSemanticSearch()

    func search(query: String, limit: Int = 20) async throws -> [LocalSearchResult] {
        try await refreshStaleRecords()
        let vector = try await LocalEmbedder.shared.query(query)
        let store = try await LocalVectorStore.shared()
        let ids = try await store.search(vector: vector, limit: limit)
        return LocalMemoStorage.localRecords(ids: ids).map(Self.result)
    }

    func refreshStaleRecords() async throws {
        let store = try await LocalVectorStore.shared()
        for record in LocalMemoStorage.localRecords() where record.embeddingVersion != LocalEmbedder.version {
            let text = Self.passage(for: record)
            if text.isEmpty {
                try await store.delete(memoId: record.id)
            } else {
                let vector = try await LocalEmbedder.shared.passage(text)
                try await store.upsert(memoId: record.id, vector: vector)
            }
            LocalMemoStorage.markEmbeddingVersion(memoId: record.id, version: LocalEmbedder.version)
        }
    }

    func delete(memoId: String) async {
        guard let store = try? await LocalVectorStore.shared() else { return }
        try? await store.delete(memoId: memoId)
    }

    private static func passage(for record: LocalMemoRecord) -> String {
        let tags = (try? JSONDecoder().decode([String].self, from: Data(record.tags.utf8))) ?? []
        let images = ((try? JSONSerialization.jsonObject(with: Data(record.metadata.utf8))) as? [String: Any])?["images"] as? [[String: Any]] ?? []
        let descriptions = images.compactMap { $0["description"] as? String }
        return [record.title, record.category, record.summary, tags.joined(separator: " "), record.searchText, descriptions.joined(separator: " ")]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func result(_ record: LocalMemoRecord) -> LocalSearchResult {
        LocalSearchResult(
            id: record.id, title: record.title?.isEmpty == false ? record.title! : "Untitled",
            category: record.category, summary: record.summary,
            tags: (try? JSONDecoder().decode([String].self, from: Data(record.tags.utf8))) ?? [],
            contentType: record.contentType, privacyMode: "local", createdAt: record.createdAt,
            url: "/memos/\(record.id)"
        )
    }
}
