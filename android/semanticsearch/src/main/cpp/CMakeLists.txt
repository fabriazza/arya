cmake_minimum_required(VERSION 3.22)
project("arya-semantic-search" LANGUAGES C CXX)
set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE OFF CACHE BOOL "" FORCE)
get_filename_component(ROOT "${CMAKE_CURRENT_LIST_DIR}/../../../../" ABSOLUTE)
set(LLAMA_SRC "${ROOT}/third_party/llama_cpp")
add_subdirectory(${LLAMA_SRC} build-llama)
add_library(arya-semantic-search SHARED
    semantic_search.cpp
    ${ROOT}/third_party/sqlite/sqlite3.c
    ${ROOT}/third_party/sqlite_vec/sqlite-vec.c
)
target_compile_definitions(arya-semantic-search PRIVATE SQLITE_CORE SQLITE_VEC_STATIC SQLITE_THREADSAFE=1)
target_include_directories(arya-semantic-search PRIVATE
    ${LLAMA_SRC}/include ${LLAMA_SRC}/ggml/include
    ${ROOT}/third_party/sqlite ${ROOT}/third_party/sqlite_vec
)
find_library(LOG_LIB log)
target_link_libraries(arya-semantic-search llama android ${LOG_LIB})
