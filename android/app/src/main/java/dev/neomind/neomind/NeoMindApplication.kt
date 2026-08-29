package dev.neomind.neomind

import android.app.Application
import dev.hotwire.core.bridge.BridgeComponentFactory
import dev.hotwire.core.config.Hotwire
import dev.hotwire.navigation.config.registerBridgeComponents
import dev.neomind.neomind.bridge.DocumentPickerComponent
import dev.neomind.neomind.bridge.ImagePickerComponent
import dev.neomind.neomind.bridge.LocalCategorizerComponent
import dev.neomind.neomind.bridge.RecorderComponent

// Registers the Phase 4 bridge components at app startup - see PLAN.md
// Phase 4. Kotlin equivalent of iOS's
// `Hotwire.registerBridgeComponents([...])` call in AppDelegate.swift.
class NeoMindApplication : Application() {
    override fun onCreate() {
        super.onCreate()

        Hotwire.registerBridgeComponents(
            BridgeComponentFactory("recorder", ::RecorderComponent),
            BridgeComponentFactory("local_categorizer", ::LocalCategorizerComponent),
            BridgeComponentFactory("image_picker", ::ImagePickerComponent),
            BridgeComponentFactory("document_picker", ::DocumentPickerComponent)
        )
    }
}
