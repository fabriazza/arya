package dev.arya.arya

import android.app.Application
import dev.hotwire.core.bridge.BridgeComponentFactory
import dev.hotwire.core.bridge.KotlinXJsonConverter
import dev.hotwire.core.config.Hotwire
import dev.hotwire.core.turbo.config.PathConfiguration
import dev.hotwire.navigation.config.registerBridgeComponents
import dev.hotwire.navigation.config.registerFragmentDestinations
import dev.hotwire.navigation.config.defaultFragmentDestination
import dev.hotwire.navigation.fragments.HotwireWebBottomSheetFragment
import dev.arya.arya.bridge.DocumentPickerComponent
import dev.arya.arya.bridge.ImagePickerComponent
import dev.arya.arya.bridge.LocalCategorizerComponent
import dev.arya.arya.bridge.LocalLinkFetcherComponent
import dev.arya.arya.bridge.RecorderComponent
import dev.arya.arya.bridge.SyncComponent
import dev.arya.arya.bridge.PrivacyTransitionComponent
import dev.arya.arya.bridge.SemanticSearchComponent

// Registers the Phase 4 bridge components at app startup - see PLAN.md
// Phase 4. Kotlin equivalent of iOS's
// `Hotwire.registerBridgeComponents([...])` call in AppDelegate.swift.
class AryaApplication : Application() {
    override fun onCreate() {
        super.onCreate()

        // Real bug found while wiring up Phase 5's SyncComponent: every
        // bridge component's `message.data<T>()`/`replyTo(event, data)`
        // calls need `Hotwire.config.jsonConverter` set - it defaults to
        // `null`, and nothing in Phase 4 ever set it (never caught because
        // Phase 4's automated tests only exercise the *wrapper* classes
        // directly, bypassing the actual bridge JSON path - see README's
        // "Tests" section). `KotlinXJsonConverter` needs every message data
        // class annotated `@Serializable` (done across all bridge/* files
        // and `Categorization`) plus the kotlinx.serialization Gradle
        // plugin (see app/build.gradle.kts).
        Hotwire.config.jsonConverter = KotlinXJsonConverter()

        Hotwire.registerBridgeComponents(
            BridgeComponentFactory("recorder", ::RecorderComponent),
            BridgeComponentFactory("local_categorizer", ::LocalCategorizerComponent),
            BridgeComponentFactory("image_picker", ::ImagePickerComponent),
            BridgeComponentFactory("document_picker", ::DocumentPickerComponent),
            BridgeComponentFactory("local_link_fetcher", ::LocalLinkFetcherComponent),
            BridgeComponentFactory("sync", ::SyncComponent),
            BridgeComponentFactory("privacy_transition", ::PrivacyTransitionComponent),
            BridgeComponentFactory("semantic_search", ::SemanticSearchComponent)
        )

        // See AryaWebFragment - hides the native title bar on every
        // screen; navigation is entirely through MainActivity's bottom
        // tab bar instead.
        Hotwire.registerFragmentDestinations(
            AryaWebFragment::class,
            HotwireWebBottomSheetFragment::class
        )
        Hotwire.defaultFragmentDestination = AryaWebFragment::class
        Hotwire.config.pathConfiguration.load(
            this,
            PathConfiguration.Location(assetFilePath = "json/path_configuration.json"),
            PathConfiguration.LoaderOptions()
        )
    }
}
