package dev.arya.arya.ondevice

/**
 * Regex-based HTML `<title>`/meta-description extraction for on-device
 * link metadata fetch (Phase 6 decision 1, `LocalLinkFetcherComponent`).
 * Split out from the bridge component itself so it's directly unit-
 * testable without a live network fetch, following the same
 * wrapper-in-ondevice/thin-bridge-component split as
 * OcrWrapper/PdfWrapper/WhisperWrapper. Mirrors iOS's
 * `LinkMetadataExtractor.swift`.
 *
 * Lightweight regex-based extraction rather than pulling in a full HTML
 * parser dependency (e.g. Jsoup) - good enough for `<title>`/
 * `<meta name="description">`, the same two fields the cloud-mode
 * `LinkFetcher` (Nokogiri) extracts.
 */
object LinkMetadataExtractor {
    private val TITLE_PATTERN = Regex("<title[^>]*>(.*?)</title>", RegexOption.DOT_MATCHES_ALL)
    private val DESCRIPTION_PATTERNS = listOf(
        Regex("<meta[^>]+name=[\"']description[\"'][^>]+content=[\"'](.*?)[\"']", RegexOption.DOT_MATCHES_ALL),
        Regex("<meta[^>]+content=[\"'](.*?)[\"'][^>]+name=[\"']description[\"']", RegexOption.DOT_MATCHES_ALL),
        Regex("<meta[^>]+property=[\"']og:description[\"'][^>]+content=[\"'](.*?)[\"']", RegexOption.DOT_MATCHES_ALL)
    )

    fun extractTitle(html: String): String =
        TITLE_PATTERN.find(html)?.groupValues?.get(1)?.let(::decodeEntities)?.trim() ?: ""

    fun extractDescription(html: String): String {
        for (pattern in DESCRIPTION_PATTERNS) {
            val match = pattern.find(html)?.groupValues?.get(1)
            if (!match.isNullOrEmpty()) return decodeEntities(match).trim()
        }
        return ""
    }

    /** `<title>`/`content="..."` values commonly contain HTML entities
     * (`&amp;`, `&#39;`, etc.) - `android.text.Html.fromHtml` decodes them
     * without pulling in a full parser dependency. */
    private fun decodeEntities(string: String): String =
        try {
            android.text.Html.fromHtml(string, android.text.Html.FROM_HTML_MODE_LEGACY).toString()
        } catch (e: Exception) {
            string
        }
}
