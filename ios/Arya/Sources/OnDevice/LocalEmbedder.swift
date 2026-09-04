import CryptoKit
import Foundation
import llama

actor LocalEmbedder {
    static let shared = LocalEmbedder()
    static let version = "multilingual-e5-small-q8_0:v1"
    static let expectedSHA256 = "e011debc1208e31bf7b6aebee2d9fc8bd2ca11694a77ed66ac9d0c9d0a877c93"
    private static let modelURL = URL(string: "https://huggingface.co/TwinSunsLLC/multilingual-e5-small-gguf/resolve/main/multilingual-e5-small-q8_0.gguf")!

    private var model: OpaquePointer?
    private var context: OpaquePointer?

    func passage(_ text: String) async throws -> [Float] { try await embed("passage: \(text)") }
    func query(_ text: String) async throws -> [Float] { try await embed("query: \(text)") }

    func deleteModel() async {
        unload()
        try? FileManager.default.removeItem(at: Self.modelPath)
        if let store = try? await LocalVectorStore.shared() { try? await store.deleteAll() }
        LocalMemoStorage.invalidateEmbeddingVersions()
    }

    private func embed(_ text: String) async throws -> [Float] {
        try await ensureLoaded()
        guard let model, let context else { throw LocalEmbeddingError.loadFailed }
        let vocab = llama_model_get_vocab(model)
        var tokens = [llama_token](repeating: 0, count: max(512, text.utf8.count + 2))
        var count = text.withCString { pointer in
            llama_tokenize(vocab, pointer, Int32(strlen(pointer)), &tokens, Int32(tokens.count), true, false)
        }
        if count < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-count))
            count = text.withCString { pointer in
                llama_tokenize(vocab, pointer, Int32(strlen(pointer)), &tokens, Int32(tokens.count), true, false)
            }
        }
        guard count > 0 else { throw LocalEmbeddingError.invalidVector }
        let usedCount = min(Int(count), 512)
        llama_memory_clear(llama_get_memory(context), false)
        let result = tokens.withUnsafeMutableBufferPointer { buffer -> Int32 in
            let batch = llama_batch_get_one(buffer.baseAddress, Int32(usedCount))
            return llama_model_has_encoder(model) ? llama_encode(context, batch) : llama_decode(context, batch)
        }
        guard result == 0 else { throw LocalEmbeddingError.invalidVector }
        guard let values = llama_get_embeddings_seq(context, 0) ?? llama_get_embeddings(context) else {
            throw LocalEmbeddingError.invalidVector
        }
        let dimension = Int(llama_model_n_embd(model))
        guard dimension == LocalVectorStore.dimension else { throw LocalEmbeddingError.invalidDimension }
        var output = (0..<dimension).map { values[$0] }
        let magnitude = sqrt(output.reduce(Float.zero) { $0 + $1 * $1 })
        guard magnitude.isFinite && magnitude > 0 else { throw LocalEmbeddingError.invalidVector }
        for index in output.indices { output[index] /= magnitude }
        return output
    }

    private func ensureLoaded() async throws {
        if model != nil, context != nil { return }
        try await ensureModel()
        llama_backend_init()
        var modelParams = llama_model_default_params()
        #if targetEnvironment(simulator)
        modelParams.n_gpu_layers = 0
        #endif
        guard let loadedModel = llama_model_load_from_file(Self.modelPath.path, modelParams) else {
            throw LocalEmbeddingError.loadFailed
        }
        var contextParams = llama_context_default_params()
        contextParams.n_ctx = 512
        contextParams.n_batch = 512
        contextParams.n_ubatch = 512
        contextParams.embeddings = true
        contextParams.pooling_type = LLAMA_POOLING_TYPE_MEAN
        guard let loadedContext = llama_init_from_model(loadedModel, contextParams) else {
            llama_model_free(loadedModel)
            throw LocalEmbeddingError.loadFailed
        }
        model = loadedModel
        context = loadedContext
    }

    private func unload() {
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil; model = nil
    }

    private func ensureModel() async throws {
        if FileManager.default.fileExists(atPath: Self.modelPath.path), try Self.sha256(Self.modelPath) == Self.expectedSHA256 { return }
        try? FileManager.default.removeItem(at: Self.modelPath)
        try FileManager.default.createDirectory(at: Self.modelPath.deletingLastPathComponent(), withIntermediateDirectories: true)
        let (temporary, response) = try await URLSession.shared.download(from: Self.modelURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LocalEmbeddingError.downloadFailed }
        guard try Self.sha256(temporary) == Self.expectedSHA256 else { throw LocalEmbeddingError.checksumMismatch }
        try? FileManager.default.removeItem(at: Self.modelPath)
        try FileManager.default.moveItem(at: temporary, to: Self.modelPath)
    }

    private static var modelPath: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent("multilingual-e5-small-q8_0.gguf")
    }

    private static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { digest.update(data: chunk) }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

enum LocalEmbeddingError: Error { case downloadFailed, checksumMismatch, loadFailed, invalidDimension, invalidVector }
