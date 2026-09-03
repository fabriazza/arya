package dev.arya.arya

import android.os.Bundle
import android.view.View
import dev.hotwire.navigation.destinations.HotwireDestinationDeepLink
import dev.hotwire.navigation.fragments.HotwireWebFragment
import dev.hotwire.navigation.R as HotwireNavigationR

// Sole registered fragment destination (see AryaApplication +
// assets/json/path_configuration.json's catch-all rule) - used for every
// page. Always hides Hotwire Native's own title bar: navigation is
// entirely through MainActivity's bottom tab bar (activity_main.xml)
// instead, for a fully native-feeling shell rather than
// web-content-under-a-browser-chrome-bar.
@HotwireDestinationDeepLink(uri = "arya://fragment/web")
class AryaWebFragment : HotwireWebFragment() {
    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        view.findViewById<View>(HotwireNavigationR.id.app_bar)?.visibility = View.GONE
    }

    override fun onStart() {
        super.onStart()
        (activity as? MainActivity)?.updateBottomBarVisibility(location)
    }
}
