#include <jni.h>
#include <android/log.h>
#include <algorithm>
#include <cmath>
#include <mutex>
#include <string>
#include <vector>
#include "llama.h"
#include "sqlite3.h"
#include "sqlite-vec.h"

static llama_model * model = nullptr;
static llama_context * context = nullptr;
static sqlite3 * database = nullptr;
static std::mutex guard;

static std::string string_from(JNIEnv * env, jstring value) {
    const char * chars = env->GetStringUTFChars(value, nullptr);
    std::string result(chars);
    env->ReleaseStringUTFChars(value, chars);
    return result;
}

static void fail(JNIEnv * env, const std::string & message) {
    jclass cls = env->FindClass("java/lang/IllegalStateException");
    env->ThrowNew(cls, message.c_str());
}

static bool sql(const char * statement) {
    char * error = nullptr;
    int rc = sqlite3_exec(database, statement, nullptr, nullptr, &error);
    if (error) sqlite3_free(error);
    return rc == SQLITE_OK;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_arya_semanticsearch_SemanticNative_loadModel(JNIEnv * env, jobject, jstring pathValue) {
    std::lock_guard<std::mutex> lock(guard);
    if (model && context) return true;
    llama_backend_init();
    auto path = string_from(env, pathValue);
    model = llama_model_load_from_file(path.c_str(), llama_model_default_params());
    if (!model) return false;
    auto params = llama_context_default_params();
    params.n_ctx = 512;
    params.n_batch = 512;
    params.n_ubatch = 512;
    params.embeddings = true;
    params.pooling_type = LLAMA_POOLING_TYPE_MEAN;
    context = llama_init_from_model(model, params);
    return context != nullptr;
}

extern "C" JNIEXPORT void JNICALL
Java_dev_arya_semanticsearch_SemanticNative_unloadModel(JNIEnv *, jobject) {
    std::lock_guard<std::mutex> lock(guard);
    if (context) { llama_free(context); context = nullptr; }
    if (model) { llama_model_free(model); model = nullptr; }
}

extern "C" JNIEXPORT jfloatArray JNICALL
Java_dev_arya_semanticsearch_SemanticNative_embed(JNIEnv * env, jobject, jstring textValue) {
    std::lock_guard<std::mutex> lock(guard);
    if (!model || !context) { fail(env, "Embedding model is not loaded"); return nullptr; }
    auto text = string_from(env, textValue);
    const auto * vocab = llama_model_get_vocab(model);
    std::vector<llama_token> tokens(512);
    int count = llama_tokenize(vocab, text.c_str(), (int32_t) text.size(), tokens.data(), (int32_t) tokens.size(), true, false);
    if (count < 0) {
        tokens.resize((size_t) -count);
        count = llama_tokenize(vocab, text.c_str(), (int32_t) text.size(), tokens.data(), (int32_t) tokens.size(), true, false);
    }
    if (count <= 0) { fail(env, "Tokenization failed"); return nullptr; }
    if (count > 512) count = 512;
    tokens.resize((size_t) count);
    llama_memory_clear(llama_get_memory(context), false);
    auto batch = llama_batch_get_one(tokens.data(), count);
    int rc = llama_model_has_encoder(model) ? llama_encode(context, batch) : llama_decode(context, batch);
    if (rc != 0) { fail(env, "Embedding inference failed"); return nullptr; }
    float * values = llama_get_embeddings_seq(context, 0);
    if (!values) values = llama_get_embeddings(context);
    if (!values) { fail(env, "Embedding output missing"); return nullptr; }
    int dimension = llama_model_n_embd(model);
    std::vector<float> normalized((size_t) dimension);
    double norm = 0;
    for (int i = 0; i < dimension; i++) norm += values[i] * values[i];
    norm = std::sqrt(norm);
    if (!std::isfinite(norm) || norm == 0) { fail(env, "Embedding output invalid"); return nullptr; }
    for (int i = 0; i < dimension; i++) normalized[(size_t) i] = (float) (values[i] / norm);
    jfloatArray result = env->NewFloatArray(dimension);
    env->SetFloatArrayRegion(result, 0, dimension, normalized.data());
    return result;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_arya_semanticsearch_SemanticNative_openStore(JNIEnv * env, jobject, jstring pathValue) {
    std::lock_guard<std::mutex> lock(guard);
    if (database) return true;
    auto path = string_from(env, pathValue);
    if (sqlite3_open(path.c_str(), &database) != SQLITE_OK) return false;
    if (sqlite3_vec_init(database, nullptr, nullptr) != SQLITE_OK) return false;
    return sql("CREATE TABLE IF NOT EXISTS vector_ids (rowid INTEGER PRIMARY KEY, memo_id TEXT NOT NULL UNIQUE)") &&
        sql("CREATE VIRTUAL TABLE IF NOT EXISTS memo_vectors USING vec0(embedding float[384] distance_metric=cosine)");
}

extern "C" JNIEXPORT void JNICALL
Java_dev_arya_semanticsearch_SemanticNative_upsert(JNIEnv * env, jobject, jstring idValue, jfloatArray vectorValue) {
    std::lock_guard<std::mutex> lock(guard);
    if (!database || env->GetArrayLength(vectorValue) != 384) { fail(env, "Invalid vector store or dimension"); return; }
    auto id = string_from(env, idValue);
    std::vector<float> vector(384);
    env->GetFloatArrayRegion(vectorValue, 0, 384, vector.data());
    sqlite3_exec(database, "BEGIN", nullptr, nullptr, nullptr);
    sqlite3_stmt * statement = nullptr;
    sqlite3_prepare_v2(database, "INSERT OR IGNORE INTO vector_ids(memo_id) VALUES (?)", -1, &statement, nullptr);
    sqlite3_bind_text(statement, 1, id.c_str(), -1, SQLITE_TRANSIENT); sqlite3_step(statement); sqlite3_finalize(statement);
    sqlite3_int64 rowid = 0;
    sqlite3_prepare_v2(database, "SELECT rowid FROM vector_ids WHERE memo_id = ?", -1, &statement, nullptr);
    sqlite3_bind_text(statement, 1, id.c_str(), -1, SQLITE_TRANSIENT);
    if (sqlite3_step(statement) == SQLITE_ROW) rowid = sqlite3_column_int64(statement, 0);
    sqlite3_finalize(statement);
    sqlite3_prepare_v2(database, "DELETE FROM memo_vectors WHERE rowid = ?", -1, &statement, nullptr);
    sqlite3_bind_int64(statement, 1, rowid); sqlite3_step(statement); sqlite3_finalize(statement);
    sqlite3_prepare_v2(database, "INSERT INTO memo_vectors(rowid, embedding) VALUES (?, ?)", -1, &statement, nullptr);
    sqlite3_bind_int64(statement, 1, rowid);
    sqlite3_bind_blob(statement, 2, vector.data(), (int) (vector.size() * sizeof(float)), SQLITE_TRANSIENT);
    int rc = sqlite3_step(statement); sqlite3_finalize(statement);
    sqlite3_exec(database, rc == SQLITE_DONE ? "COMMIT" : "ROLLBACK", nullptr, nullptr, nullptr);
    if (rc != SQLITE_DONE) fail(env, sqlite3_errmsg(database));
}

extern "C" JNIEXPORT jobjectArray JNICALL
Java_dev_arya_semanticsearch_SemanticNative_search(JNIEnv * env, jobject, jfloatArray vectorValue, jint limit) {
    std::lock_guard<std::mutex> lock(guard);
    jclass stringClass = env->FindClass("java/lang/String");
    if (!database || env->GetArrayLength(vectorValue) != 384) return env->NewObjectArray(0, stringClass, nullptr);
    std::vector<float> vector(384); env->GetFloatArrayRegion(vectorValue, 0, 384, vector.data());
    int safeLimit = std::max(1, std::min((int) limit, 100));
    std::string query = "SELECT ids.memo_id FROM (SELECT rowid, distance FROM memo_vectors WHERE embedding MATCH ? AND k = ?) AS vectors JOIN vector_ids AS ids ON ids.rowid = vectors.rowid ORDER BY vectors.distance";
    sqlite3_stmt * statement = nullptr;
    if (sqlite3_prepare_v2(database, query.c_str(), -1, &statement, nullptr) != SQLITE_OK) { fail(env, sqlite3_errmsg(database)); return nullptr; }
    sqlite3_bind_blob(statement, 1, vector.data(), (int) (vector.size() * sizeof(float)), SQLITE_TRANSIENT);
    sqlite3_bind_int(statement, 2, safeLimit);
    std::vector<std::string> ids;
    while (sqlite3_step(statement) == SQLITE_ROW) ids.emplace_back((const char *) sqlite3_column_text(statement, 0));
    sqlite3_finalize(statement);
    jobjectArray result = env->NewObjectArray((jsize) ids.size(), stringClass, nullptr);
    for (size_t i = 0; i < ids.size(); i++) env->SetObjectArrayElement(result, (jsize) i, env->NewStringUTF(ids[i].c_str()));
    return result;
}

extern "C" JNIEXPORT void JNICALL
Java_dev_arya_semanticsearch_SemanticNative_delete(JNIEnv * env, jobject, jstring idValue) {
    std::lock_guard<std::mutex> lock(guard);
    if (!database) return;
    auto id = string_from(env, idValue); sqlite3_stmt * statement = nullptr; sqlite3_int64 rowid = 0;
    sqlite3_prepare_v2(database, "SELECT rowid FROM vector_ids WHERE memo_id = ?", -1, &statement, nullptr);
    sqlite3_bind_text(statement, 1, id.c_str(), -1, SQLITE_TRANSIENT); if (sqlite3_step(statement) == SQLITE_ROW) rowid = sqlite3_column_int64(statement, 0); sqlite3_finalize(statement);
    sqlite3_prepare_v2(database, "DELETE FROM memo_vectors WHERE rowid = ?", -1, &statement, nullptr); sqlite3_bind_int64(statement, 1, rowid); sqlite3_step(statement); sqlite3_finalize(statement);
    sqlite3_prepare_v2(database, "DELETE FROM vector_ids WHERE rowid = ?", -1, &statement, nullptr); sqlite3_bind_int64(statement, 1, rowid); sqlite3_step(statement); sqlite3_finalize(statement);
}

extern "C" JNIEXPORT void JNICALL Java_dev_arya_semanticsearch_SemanticNative_clear(JNIEnv *, jobject) {
    std::lock_guard<std::mutex> lock(guard); if (database) { sql("DELETE FROM memo_vectors"); sql("DELETE FROM vector_ids"); }
}
extern "C" JNIEXPORT void JNICALL Java_dev_arya_semanticsearch_SemanticNative_close(JNIEnv *, jobject) {
    std::lock_guard<std::mutex> lock(guard); if (database) { sqlite3_close(database); database = nullptr; }
}
