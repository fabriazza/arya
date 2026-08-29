plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "dev.neomind.neomind"
    compileSdk = 36
    ndkVersion = "27.2.12479018"

    defaultConfig {
        applicationId = "dev.neomind.neomind"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        // Rails dev server base URL - see PLAN.md "Base URL" / README
        // "Mobile shells". 10.0.2.2 is the emulator's host-loopback alias;
        // override via -PneoMindServerUrl=... for a real device on your
        // LAN (see README).
        val serverUrl = (project.findProperty("neoMindServerUrl") as String?)
            ?: "http://10.0.2.2:3000"
        buildConfigField("String", "NEOMIND_SERVER_URL", "\"$serverUrl\"")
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

    implementation("androidx.core:core-ktx:1.13.1")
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

    // On-device PDF text extraction (bridge--document-picker) - PDFium has
    // no ergonomic Android text-extraction API, see PLAN.md's Android PDF
    // decision (confirmed).
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")

    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
}
