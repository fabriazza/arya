plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.serialization")
    id("com.google.devtools.ksp")
}

android {
    namespace = "dev.arya.arya"
    compileSdk = 36
    ndkVersion = "27.2.12479018"

    defaultConfig {
        applicationId = "dev.arya.arya"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        // Rails dev server base URL - see PLAN.md "Base URL" / README
        // "Mobile shells". Real-device testing is this project's primary
        // manual target, so default to the current LAN development host.
        // 10.0.2.2 only works inside an emulator and left physical-device
        // builds on Hotwire's progress screen forever. Override via
        // -PAryaServerUrl=http://10.0.2.2:3000 when using an emulator.
        val serverUrl = (project.findProperty("AryaServerUrl") as String?)
            ?: "http://192.168.1.95:3000"
        buildConfigField("String", "ARYA_SERVER_URL", "\"$serverUrl\"")
    }

    buildFeatures {
        buildConfig = true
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
    implementation(project(":whisper"))
    implementation(project(":aichat"))
    implementation(project(":semanticsearch"))

    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.core:core-splashscreen:1.0.1")
    implementation("com.google.android.material:material:1.12.0")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.fragment:fragment-ktx:1.8.4")
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.9.0")

    // Hotwire Native shell - see PLAN.md Phase 4.
    implementation("dev.hotwire:core:1.3.1")
    implementation("dev.hotwire:navigation-fragments:1.3.1")

    // On-device OCR (bridge--image-picker) - see PLAN.md's OCR decision
    // (native ML Kit over Tesseract.js).
    implementation("com.google.mlkit:text-recognition:16.0.1")

    // On-device semantic image classification (bridge--image-picker, Phase
    // 6 decision 7) - a *distinct* signal from OCR (what an image depicts,
    // not what it says), used even when there's no legible text at all
    // (e.g. a photo of a cat). Bundled/auto-managed model, same ergonomics
    // as text-recognition above.
    implementation("com.google.mlkit:image-labeling:17.0.9")

    // On-device PDF text extraction (bridge--document-picker) - PDFium has
    // no ergonomic Android text-extraction API, see PLAN.md's Android PDF
    // decision (confirmed).
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")

    // Phase 5: on-device SQLite index + sync (see PLAN.md Phase 5) - Room
    // is fine here (unlike a bespoke sqlite-vec-enabled build) precisely
    // because sqlite-vec/extension-loading is deferred whole-cloth to
    // Phase 8 (decision 5), so the stock Android SQLite driver Room uses
    // is sufficient.
    implementation("androidx.room:room-runtime:2.8.4")
    implementation("androidx.room:room-ktx:2.8.4")
    ksp("androidx.room:room-compiler:2.8.4")

    // Real bug found while wiring up SyncComponent (PLAN.md Phase 5): every
    // bridge component's `message.data<T>()`/`replyTo(event, data)` calls
    // (Recorder/LocalCategorizer/ImagePicker/DocumentPicker, Phase 4, and
    // this phase's Sync) route through `Hotwire.config.jsonConverter`,
    // which defaults to `null` - nothing in Phase 4 ever set it, so every
    // one of those calls would have thrown
    // `IllegalStateException("A Hotwire.config.jsonConverter must be set...")`
    // at runtime (never caught because Phase 4's automated tests only
    // exercise the *wrapper* classes directly, bypassing the actual bridge
    // JSON path - see README's "Tests" section). Fixed in
    // AryaApplication.kt by registering `KotlinXJsonConverter()`, which
    // needs the kotlinx.serialization runtime + compiler plugin (see
    // `plugins` above) and every message data class annotated
    // `@Serializable` (done across all bridge/* files).
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")

    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
}
