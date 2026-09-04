import XCTest
@testable import Arya

final class LocalVectorStoreTests: XCTestCase {
    func testCosineSearchAndDelete() async throws {
        let store = try await LocalVectorStore.shared()
        let first = UUID().uuidString
        let second = UUID().uuidString
        var x = [Float](repeating: 0, count: 384); x[0] = 1
        var y = [Float](repeating: 0, count: 384); y[1] = 1
        try await store.upsert(memoId: first, vector: x)
        try await store.upsert(memoId: second, vector: y)

        let hits = try await store.search(vector: x, limit: 20)
        XCTAssertEqual(first, hits.first)

        try await store.delete(memoId: first)
        let afterDelete = try await store.search(vector: x, limit: 20)
        XCTAssertFalse(afterDelete.contains(first))
        try await store.delete(memoId: second)
    }

    func testRejectsWrongDimension() async throws {
        let store = try await LocalVectorStore.shared()
        do {
            try await store.upsert(memoId: UUID().uuidString, vector: [1, 2])
            XCTFail("Expected invalid dimension")
        } catch LocalVectorError.invalidDimension {
        }
    }
}
