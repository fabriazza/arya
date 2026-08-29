import Foundation

/// Sandbox file layout for local ("Full Privacy") mode content - keyed by
/// the memo's uuid (generated server-side up front and threaded through as
/// a hidden `memo[id]` field / bridge message `memoId`, see PLAN.md "Local
/// content & sequencing"). Raw content written here is NEVER uploaded -
/// only the derived metadata (title/category/tags/summary) produced by
/// LlmWrapper leaves the device, via the normal Rails form submit.
///
/// NOTE: this is deliberately just a filesystem convention for Phase 4 - it
/// does not build the on-device SQLite index/sync described in the spec's
/// Phase 5; see PLAN.md's `TODO(Phase 5)` marker.
enum LocalMemoStorage {
    private static var rootDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("NeoMindMemos", isDirectory: true)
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
}
