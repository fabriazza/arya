package dev.arya.semanticsearch

object SemanticNative {
    init { System.loadLibrary("arya-semantic-search") }

    external fun loadModel(path: String): Boolean
    external fun unloadModel()
    external fun embed(text: String): FloatArray
    external fun openStore(path: String): Boolean
    external fun upsert(memoId: String, vector: FloatArray)
    external fun search(vector: FloatArray, limit: Int): Array<String>
    external fun delete(memoId: String)
    external fun clear()
    external fun close()
}
