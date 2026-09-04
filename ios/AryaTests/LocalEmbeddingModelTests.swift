import XCTest
@testable import Arya

final class LocalEmbeddingModelTests: XCTestCase {
    func testMultilingualE5ProducesNormalizedItalianRetrievalVectors() async throws {
        let query = try await LocalEmbedder.shared.query("Quali destinazioni di viaggio ho salvato?")
        let travel = try await LocalEmbedder.shared.passage("Weekend a Firenze, musei e colline toscane")
        let cooking = try await LocalEmbedder.shared.passage("Ricetta del pane con farina e lievito")

        XCTAssertEqual(384, query.count)
        XCTAssertEqual(1, sqrt(query.reduce(Float.zero) { $0 + $1 * $1 }), accuracy: 0.001)
        XCTAssertGreaterThan(dot(query, travel), dot(query, cooking))
    }

    private func dot(_ lhs: [Float], _ rhs: [Float]) -> Float {
        zip(lhs, rhs).reduce(Float.zero) { $0 + $1.0 * $1.1 }
    }
}
