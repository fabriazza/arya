# Adapted from ggml-org/llama.cpp's examples/llama.android/lib/src/main/cpp/CMakeLists.txt
# (commit cc83d7b4824f73cfdda4dfbb47ee39804f71b328) - see android/third_party/README.md.
#
# Differences from upstream: upstream lives *inside* the llama.cpp repo
# checkout and locates LLAMA_SRC via relative-path counting; here it points
# at the vendored copy in android/third_party/llama_cpp (see that
# directory's README). Also dropped KleidiAI/SME runtime CPU dispatch
# (GGML_CPU_KLEIDIAI/GGML_CPU_ALL_VARIANTS/GGML_BACKEND_DL) which needs a
# newer NDK (r29) than the one this project installs (r27, shared with the
# whisper.cpp build) - trades a bit of peak performance on very recent Arm
# chips for one consistent NDK toolchain across both native libraries.
cmake_minimum_required(VERSION 3.22)

project("ai-chat" VERSION 1.0.0 LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED true)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED true)

if(NOT DEFINED LLAMA_SRC)
    set(LLAMA_SRC ${CMAKE_CURRENT_LIST_DIR}/../../../../../third_party/llama_cpp)
endif()
get_filename_component(LLAMA_SRC ${LLAMA_SRC} ABSOLUTE)

set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
# Build ggml (and llama) as static libs absorbed into libai-chat.so, not
# their own libggml*.so/libllama.so - :whisper vendors its own,
# differently-built copy of ggml, and Android's APK packaging can't have
# two same-named .so files from two unrelated builds - see PLAN.md Phase 4
# Android notes. (Upstream's own CMakeLists.txt used ON here, relying on
# GGML_BACKEND_DL's dynamic backend loading, which we disabled below.)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON ON CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE OFF CACHE BOOL "" FORCE)

add_subdirectory(${LLAMA_SRC} build-llama)

add_library(${CMAKE_PROJECT_NAME} SHARED ai_chat.cpp)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE
    ${LLAMA_SRC}
    ${LLAMA_SRC}/common
    ${LLAMA_SRC}/include
    ${LLAMA_SRC}/ggml/include
    ${LLAMA_SRC}/ggml/src
)

find_library(LOG_LIB log)
target_link_libraries(${CMAKE_PROJECT_NAME}
    llama
    llama-common
    android
    ${LOG_LIB}
)
