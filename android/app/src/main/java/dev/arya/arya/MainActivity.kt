package dev.arya.arya

import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.ImageButton
import androidx.activity.enableEdgeToEdge
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updateLayoutParams
import com.google.android.material.bottomnavigation.BottomNavigationView
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.navigator.NavigatorHost
import dev.hotwire.navigation.util.applyDefaultImeWindowInsets

// Thin Hotwire Native shell - see PLAN.md Phase 4 "Two new native shell
// projects". All product logic (Memo model, views, controllers, background
// jobs) lives in the Rails app; this project only exists to host a
// WebView via Hotwire Native's Navigator, register the Phase 4 bridge
// components, and provide the native bottom tab bar (Memos, Settings,
// plus a floating "+" for New memo) - see app/javascript/controllers/bridge/*.js on the Rails
// side for the matching web halves and the wire protocol each bridge
// component speaks.
class MainActivity : HotwireActivity() {
    private val navigator get() =
        (supportFragmentManager.findFragmentById(R.id.main_nav_host) as NavigatorHost).navigator

    // Devise auth screens (login/signup/forgot password/etc.) - matches
    // app/assets/tailwind/application.css's dark: story and the Rails-side
    // path checks. The bottom bar makes no sense there (nothing to
    // navigate to before signing in), and per design the status bar is
    // allowed to overlap the (purely decorative) top margin there too -
    // only non-auth screens get the top inset padding below.
    private val authPathPatterns = listOf(
        Regex("^/users/sign_in$"),
        Regex("^/users/sign_up$"),
        Regex("^/users/password(/|$)"),
        Regex("^/users/confirmation(/|$)"),
        Regex("^/users/unlock(/|$)")
    )

    // Captured once from the real system inset (see onCreate) rather than
    // a hardcoded guess - status bar height varies by device/notch.
    // CSS env(safe-area-inset-top) does *not* reliably reach content
    // rendered inside this WebView the way it would in a normal browser
    // tab, so the top inset is applied natively here instead, mirroring
    // the bottom bar's clearance padding below.
    private var statusBarInsetPx = 0
    private var fabBaseBottomMarginPx = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        findViewById<View>(R.id.main_nav_host).applyDefaultImeWindowInsets()
        configureBottomBar()

        val bottomNav = findViewById<BottomNavigationView>(R.id.bottom_nav)
        val newMemoButton = findViewById<ImageButton>(R.id.fab_new_memo)
        fabBaseBottomMarginPx = (newMemoButton.layoutParams as ViewGroup.MarginLayoutParams).bottomMargin

        // Target SDK 35+ is edge-to-edge, so system navigation occupies app
        // window. Keep app tab bar and center action fully above 3-button or
        // gesture navigation instead of allowing system controls to overlay it.
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.root)) { _, insets ->
            val statusBars = insets.getInsets(WindowInsetsCompat.Type.statusBars())
            val navigationBars = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
            statusBarInsetPx = statusBars.top

            // Extend bar surface through system navigation area. Keep its
            // icon/label content in the original 64dp area by turning the
            // navigation inset into bottom padding instead of a margin.
            val barContentHeightPx = (64 * resources.displayMetrics.density).toInt()
            bottomNav.updateLayoutParams<ViewGroup.MarginLayoutParams> {
                height = barContentHeightPx + navigationBars.bottom
                bottomMargin = 0
            }
            // Material may reapply its own inset padding during dispatch,
            // so enforce one exact inset after that pass completes.
            bottomNav.post {
                bottomNav.setPadding(
                    bottomNav.paddingLeft,
                    bottomNav.paddingTop,
                    bottomNav.paddingRight,
                    navigationBars.bottom
                )
                bottomNav.updateLayoutParams<ViewGroup.MarginLayoutParams> {
                    height = barContentHeightPx + navigationBars.bottom
                    bottomMargin = 0
                }
            }
            newMemoButton.updateLayoutParams<ViewGroup.MarginLayoutParams> {
                bottomMargin = fabBaseBottomMarginPx + navigationBars.bottom
            }

            insets
        }
    }

    override fun navigatorConfigurations() = listOf(
        NavigatorConfiguration(
            name = "main",
            startLocation = BuildConfig.ARYA_SERVER_URL,
            navigatorHostId = R.id.main_nav_host
        )
    )

    /** Called by AryaWebFragment on every page as it starts. */
    fun updateBottomBarVisibility(location: String) {
        val path = runCatching { Uri.parse(location).path.orEmpty() }.getOrDefault("")
        val isAuthPath = authPathPatterns.any { it.containsMatchIn(path) }
        val visible = !isAuthPath

        val bottomNav = findViewById<BottomNavigationView>(R.id.bottom_nav)
        bottomNav.visibility = if (visible) View.VISIBLE else View.GONE
        findViewById<ImageButton>(R.id.fab_new_memo).visibility = if (visible) View.VISIBLE else View.GONE

        // Keep the selected tab in sync with whatever page is actually
        // showing, since taps on the web app's own links (not just the tab
        // bar) can also move between /settings and everything else.
        if (visible) {
            val selectedId = if (path.startsWith("/settings")) R.id.menu_settings else R.id.menu_memos
            if (bottomNav.selectedItemId != selectedId) {
                bottomNav.setOnItemSelectedListener(null)
                bottomNav.selectedItemId = selectedId
                bottomNav.setOnItemSelectedListener { item -> onTabSelected(item.itemId) }
            }
        }

        // The bar floats on top of the WebView (CoordinatorLayout, both
        // full-size siblings) rather than pushing it up via normal layout
        // flow, so its own content would otherwise render underneath the
        // opaque bar - pad the bottom of the page instead. Same idea for
        // the top: edge-to-edge means content starts at y=0 under the
        // status bar unless we pad for it (see statusBarInsetPx above).
        val bottomInsetPx = if (visible) {
            // BottomNavigationView's own height (~64dp with labels) plus
            // extra clearance for the center FAB, which floats above it.
            (92 * resources.displayMetrics.density).toInt()
        } else {
            0
        }
        val topInsetPx = if (isAuthPath) 0 else statusBarInsetPx

        val webHost = findViewById<View>(R.id.main_nav_host)
        webHost.setPadding(webHost.paddingLeft, topInsetPx, webHost.paddingRight, bottomInsetPx)
    }

    private fun onTabSelected(itemId: Int): Boolean {
        val url = when (itemId) {
            R.id.menu_settings -> "${BuildConfig.ARYA_SERVER_URL}/settings"
            else -> BuildConfig.ARYA_SERVER_URL
        }
        navigator.route(url)
        return true
    }

    private fun configureBottomBar() {
        findViewById<BottomNavigationView>(R.id.bottom_nav).setOnItemSelectedListener { item ->
            onTabSelected(item.itemId)
        }
        findViewById<ImageButton>(R.id.fab_new_memo).setOnClickListener {
            navigator.route("${BuildConfig.ARYA_SERVER_URL}/memos/new")
        }
    }
}
