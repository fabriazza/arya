package dev.neomind.neomind

import android.os.Bundle
import android.view.View
import androidx.activity.enableEdgeToEdge
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.util.applyDefaultImeWindowInsets

// Thin Hotwire Native shell - see PLAN.md Phase 4 "Two new native shell
// projects". All product logic (Memo model, views, controllers, background
// jobs) lives in the Rails app; this project only exists to host a
// WebView via Hotwire Native's Navigator and register the Phase 4 bridge
// components (native STT/LLM/OCR/document-extraction), each of which only
// acts for `privacy_mode: local` memos - see
// app/javascript/controllers/bridge/*.js on the Rails side for the
// matching web halves and the wire protocol each component speaks.
class MainActivity : HotwireActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        findViewById<View>(R.id.main_nav_host).applyDefaultImeWindowInsets()
    }

    override fun navigatorConfigurations() = listOf(
        NavigatorConfiguration(
            name = "main",
            startLocation = BuildConfig.NEOMIND_SERVER_URL,
            navigatorHostId = R.id.main_nav_host
        )
    )
}
