import GRDB
import XCTest
@testable import Arya

final class SemanticSearchStorageTests: XCTestCase {
    func testSearchTextIsDeviceOnlyAndInvalidatesEmbeddingVersion() throws {
        let id = UUID().uuidString
        LocalMemoStorage.updateManifest(memoId: id) {
            $0.privacyMode = "local"
            $0.embeddingVersion = LocalEmbedder.version
        }
        LocalMemoStorage.saveSearchText(memoId: id, text: "Transcript: viaggio a Firenze")

        let record = try LocalMemoStorage.dbQueue.read { try LocalMemoRecord.fetchOne($0, key: id) }
        XCTAssertEqual("Transcript: viaggio a Firenze", record?.searchText)
        XCTAssertNil(record?.embeddingVersion)
    }

    func testOfflineQueueHydratesSearchableMetadata() throws {
        let id = UUID().uuidString
        LocalMemoStorage.queueChange(method: "POST", path: "/memos", params: [
            "memo[id]": .string(id), "memo[title]": .string("Offline trip"),
            "memo[privacy_mode]": .string("local"), "memo[content_type]": .string("text"),
            "memo[tags][]": .array(["travel"])
        ])
        let record = LocalMemoStorage.localRecords(ids: [id]).first
        XCTAssertEqual("Offline trip", record?.title)
        XCTAssertEqual("local", record?.privacyMode)
        XCTAssertEqual("[\"travel\"]", record?.tags)
    }
}
