package dev.arya.arya.bridge

import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LinkMetadataExtractor
import dev.arya.arya.ondevice.LocalMemoStorage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL

@Serializable
private data class FetchMessageData(val url: String)
@Serializable
private data class LinkMetadataMessageData(val title: String, val description: String)

@Serializable
private data class LinkEntry(val url: String, val title: String? = null, val description: String? = null)
@Serializable
private data class RegisterLinksMessageData(val memoId: String, val links: List<LinkEntry>)
@Serializable
private class RegisterLinksAckReply

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/local_link_fetcher_controller.js (6th
 * bridge component, PLAN.md Phase 6 decision 1). Fetches a URL's page and
 * extracts its <title>/meta-description natively (via
 * [LinkMetadataExtractor]) - a plain OkHttp/HttpURLConnection request has
 * no browser-style CORS restriction, unlike a plain JS `fetch()` against
 * an arbitrary third-party site from inside the WebView, so this is what
 * makes local ("Full Privacy") mode's link memos reliable for real-world
 * sites. The raw page content (and the URL itself) never reach the server
 * - only the derived title/description feed on-device categorization,
 * mirroring OCR/document extracted text.
 *
 * Protocol:
 *   web -> native "fetch" { url }
 *   native -> web replyTo("fetch") { title, description }
 */
class LocalLinkFetcherComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        when (message.event) {
            "fetch" -> handleFetch(message)
            "registerLinks" -> handleRegisterLinks(message)
        }
    }

    private fun handleFetch(message: Message) {
        val data = message.data<FetchMessageData>() ?: return

        scope.launch {
            val html = withContext(Dispatchers.IO) {
                try {
                    fetchHtml(data.url)
                } catch (e: Exception) {
                    ""
                }
            }
            val title = LinkMetadataExtractor.extractTitle(html)
            val description = LinkMetadataExtractor.extractDescription(html)
            replyTo("fetch", LinkMetadataMessageData(title, description))
        }
    }

    // Phase 7: persists the raw URL(s) - plus their fetched title/
    // description, mirrored into local metadata - into the manifest. Like
    // typed text, a link has no separate raw file and nothing a cloud job
    // can re-derive it from later (see plans/phase7.md, architecture mapping §5).
    private fun handleRegisterLinks(message: Message) {
        val data = message.data<RegisterLinksMessageData>() ?: return
        val context = delegate.destination.fragment.requireContext()
        val entries = data.links.map { Triple(it.url, it.title ?: "", it.description ?: "") }

        scope.launch {
            LocalMemoStorage.registerLinks(context, data.memoId, entries)
            replyTo("registerLinks", RegisterLinksAckReply())
        }
    }

    private fun fetchHtml(url: String): String {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 10_000
        connection.readTimeout = 10_000
        connection.requestMethod = "GET"

        return try {
            BufferedReader(InputStreamReader(connection.inputStream)).use { reader ->
                reader.readText()
            }
        } finally {
            connection.disconnect()
        }
    }
}
