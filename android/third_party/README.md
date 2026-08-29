# Vendored native ML sources (Phase 4)

Plain vendored copies (not git submodules) of the subset of two upstream C/C++
projects needed to build NeoMind's on-device STT/LLM bridge components (see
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
