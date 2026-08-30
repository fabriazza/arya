require "net/http"
require "nokogiri"

# Cloud-mode link metadata fetch (spec section 5.C), Phase 6 decision 1:
# given a URL, fetches the page and extracts <title> / meta description.
#
# Cloud mode only. Local ("Full Privacy") mode fetches the equivalent
# metadata natively via `bridge--local_link_fetcher` instead of routing
# through this class - the raw page content of a locally-added link must
# never cross to the server (spec section 3 privacy guarantee), only the
# derived title/description (used for on-device categorization) do, and
# even those never leave the device per the same guarantee `text_content`
# already gets for other content types.
class LinkFetcher
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 10
  MAX_REDIRECTS = 5

  # @param url [String]
  # @return [Hash] { "title" => String|nil, "description" => String|nil }
  # @raise [LinkFetchError] on an invalid URL, network error, or non-2xx response
  def fetch(url, redirects_left: MAX_REDIRECTS)
    uri = parse_uri(url)

    response = Net::HTTP.start(
      uri.host, uri.port,
      use_ssl: uri.scheme == "https",
      open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT
    ) { |http| http.request(Net::HTTP::Get.new(uri)) }

    case response
    when Net::HTTPRedirection
      raise LinkFetchError, "too many redirects for #{url}" if redirects_left <= 0

      location = response["location"]
      raise LinkFetchError, "redirect with no Location header for #{url}" if location.blank?

      fetch(URI.join(uri, location).to_s, redirects_left: redirects_left - 1)
    when Net::HTTPSuccess
      parse_metadata(response.body)
    else
      raise LinkFetchError, "request to #{url} failed (#{response.code})"
    end
  rescue LinkFetchError
    raise
  rescue StandardError => e
    raise LinkFetchError, "error fetching #{url}: #{e.message}"
  end

  private

  def parse_uri(url)
    uri = URI.parse(url)
    raise LinkFetchError, "unsupported URL scheme for #{url}" unless %w[http https].include?(uri.scheme)

    uri
  rescue URI::InvalidURIError => e
    raise LinkFetchError, "invalid URL #{url}: #{e.message}"
  end

  def parse_metadata(html)
    doc = Nokogiri::HTML(html)
    title = doc.at_css("title")&.text&.strip.presence
    description =
      doc.at_css('meta[name="description"]')&.attr("content")&.strip.presence ||
      doc.at_css('meta[property="og:description"]')&.attr("content")&.strip.presence

    { "title" => title, "description" => description }
  end
end
