# Adapted from ggml-org/whisper.cpp's examples/whisper.android/lib/src/main/jni/whisper/CMakeLists.txt
# (commit c4ac0012a8f5a2082dfca6aad4ddfd8b2c02b337) - see android/third_party/README.md.
#
# Differences from upstream: upstream lives *inside* the whisper.cpp repo
# checkout and locates WHISPER_LIB_DIR via relative-path counting; here it
# points at the vendored copy in android/third_party/whisper_cpp (see that
# directory's README). Also dropped the runtime-detected armeabi-v7a/
# arm64 fp16 variant targets - NeoMind only ships arm64-v8a (see app's
# build.gradle.kts abiFilters), so a single "whisper" target is enough.
cmake_minimum_required(VERSION 3.22)

project(whisper.cpp)

set(CMAKE_CXX_STANDARD 17)

if(NOT DEFINED WHISPER_LIB_DIR)
    set(WHISPER_LIB_DIR ${CMAKE_CURRENT_LIST_DIR}/../../../../../third_party/whisper_cpp)
endif()
get_filename_component(WHISPER_LIB_DIR ${WHISPER_LIB_DIR} ABSOLUTE)

set(
    SOURCE_FILES
    ${WHISPER_LIB_DIR}/src/whisper.cpp
    ${CMAKE_CURRENT_LIST_DIR}/jni.c
)

find_library(LOG_LIB log)

add_library(whisper SHARED ${SOURCE_FILES})

target_compile_definitions(whisper PUBLIC GGML_USE_CPU)
target_compile_definitions(whisper PRIVATE WHISPER_VERSION="1.9.3")

# Build ggml as a static lib absorbed into libwhisper.so, not its own
# libggml*.so - :aichat (llama.cpp) vendors its own, differently-built copy
# of ggml, and Android's APK packaging can't have two same-named .so files
# (lib/arm64-v8a/libggml-base.so etc.) from two unrelated builds - see
# PLAN.md Phase 4 Android notes.
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

if (NOT ${CMAKE_BUILD_TYPE} STREQUAL "Debug")
    target_compile_options(whisper PRIVATE -O3)
    target_compile_options(whisper PRIVATE -fvisibility=hidden -fvisibility-inlines-hidden)
    target_compile_options(whisper PRIVATE -ffunction-sections -fdata-sections)
    target_link_options(whisper PRIVATE -Wl,--gc-sections)
    target_link_options(whisper PRIVATE -Wl,--exclude-libs,ALL)
endif ()

add_subdirectory(${WHISPER_LIB_DIR}/ggml ggml-build)
target_link_libraries(whisper ${LOG_LIB} android ggml)

target_include_directories(whisper PRIVATE
    ${WHISPER_LIB_DIR}
    ${WHISPER_LIB_DIR}/src
    ${WHISPER_LIB_DIR}/include
    ${WHISPER_LIB_DIR}/ggml/include
    ${WHISPER_LIB_DIR}/ggml/src
    ${WHISPER_LIB_DIR}/ggml/src/ggml-cpu
)
