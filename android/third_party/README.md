# Vendored native ML sources (Phase 4)

Plain vendored copies (not git submodules) of the subset of two upstream C/C++
projects needed to build Arya's on-device STT/LLM bridge components (see
PLAN.md's Android section). Pruned to just the directories their own
`CMakeLists.txt` actually needs when built as a subdirectory (not
standalone) - no tests/tools/examples/docs/models.

## `whisper_cpp/` - speech-to-text

- Upstream: https://github.com/ggml-org/whisper.cpp
- Pinned commit: `c4ac0012a8f5a2082dfca6aad4ddfd8b2c02b337` (`master`)
- Vendored: `CMakeLists.txt`, `ggml/`, `src/`, `include/`, `LICENSE`
- Used by: `android/app/src/main/cpp/whisper/` (JNI glue, vendored from
  `ggml-org/whisper.cpp`'s own `examples/whisper.android/lib` - see that
  directory's own note for exact provenance)

## `llama_cpp/` - local LLM (SmolLM2 GGUF inference)

- Upstream: https://github.com/ggml-org/llama.cpp
- Pinned commit: `cc83d7b4824f73cfdda4dfbb47ee39804f71b328` (`master`)
- Vendored: `CMakeLists.txt`, `ggml/`, `src/`, `include/`, `common/`,
  `vendor/`, `cmake/`, `LICENSE`
- Used by: `android/app/src/main/cpp/aichat/` (JNI glue, vendored from
  `ggml-org/llama.cpp`'s own `examples/llama.android/lib` - see that
  directory's own note for exact provenance)

## `sqlite/` + `sqlite_vec/` - local semantic vector search

- SQLite amalgamation: 3.46.1 from `sqlite-amalgamation-3460100.zip` (`sqlite3.c` SHA-256 `6c35bc5f7f85eac9c49928bacbb02bb694b547aabf69197e058cca245ad80e83`).
- sqlite-vec: v0.1.9 release amalgamation (`sqlite-vec.c` SHA-256 `ba081a47fa02eadc3cf6b16c314b695b84081269349aac722b4efa338fe8fd85`).
- Used by `:semanticsearch`, compiled statically into `libarya-semantic-search.so`; not loaded into Android framework SQLite/Room.
- Embedding model: `TwinSunsLLC/multilingual-e5-small-gguf`, Q8_0, SHA-256 `e011debc1208e31bf7b6aebee2d9fc8bd2ca11694a77ed66ac9d0c9d0a877c93`; downloaded at runtime, never committed.

## Updating

```bash
rm -rf android/third_party/whisper_cpp
git clone --depth 1 https://github.com/ggml-org/whisper.cpp.git /tmp/whisper_cpp_src
mkdir android/third_party/whisper_cpp
cp -R /tmp/whisper_cpp_src/{ggml,src,include,CMakeLists.txt,LICENSE} android/third_party/whisper_cpp/

rm -rf android/third_party/llama_cpp
git clone --depth 1 https://github.com/ggml-org/llama.cpp.git /tmp/llama_cpp_src
mkdir android/third_party/llama_cpp
cp -R /tmp/llama_cpp_src/{ggml,src,include,common,vendor,cmake,CMakeLists.txt,LICENSE} android/third_party/llama_cpp/
```

Re-check `android/app/src/main/cpp/{whisper,aichat}/CMakeLists.txt` and the
JNI glue still match upstream's example apps after updating - both were
adapted (not copied verbatim) for our directory layout and a shared,
simpler CMake configuration (single NDK toolchain, no KleidiAI/SME dispatch,
no CLBlast) - see file-level comments in each.
