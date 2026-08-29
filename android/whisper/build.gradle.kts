// Android library module wrapping whisper.cpp's official Android JNI
// bindings (com.whispercpp.whisper), vendored from
// ggml-org/whisper.cpp's examples/whisper.android/lib - see
// android/third_party/README.md for provenance. Kept as its own module
// (not merged into :app or :aichat) because whisper.cpp and llama.cpp each
// vendor their own `ggml` with identically-named CMake targets - combining
// both native builds under one CMake configure pass fails with duplicate
// target errors. See PLAN.md Phase 4 Android notes.
plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.whispercpp.whisper"
    compileSdk = 36
    ndkVersion = "27.2.12479018"

    defaultConfig {
        minSdk = 26

        ndk {
            abiFilters += "arm64-v8a"
        }
        externalNativeBuild {
            cmake {
                arguments += "-DCMAKE_BUILD_TYPE=Release"
            }
        }
    }

    externalNativeBuild {
        cmake {
            path("src/main/cpp/whisper/CMakeLists.txt")
            version = "3.31.6"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlin {
        jvmToolchain(17)
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
}
