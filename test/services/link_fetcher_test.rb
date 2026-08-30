require "test_helper"

class LinkFetcherTest < ActiveSupport::TestCase
  test "returns title and meta description on success" do
    html = <<~HTML
      <html><head>
        <title>Tuscany Wine Guide</title>
        <meta name="description" content="A guide to Tuscan wineries.">
      </head><body></body></html>
    HTML
    stub_request(:get, "http://example.com/wine").to_return(status: 200, body: html)

    result = LinkFetcher.new.fetch("http://example.com/wine")

    assert_equal "Tuscany Wine Guide", result["title"]
    assert_equal "A guide to Tuscan wineries.", result["description"]
  end

  test "falls back to og:description when name=description is absent" do
    html = <<~HTML
      <html><head>
        <title>Recipe</title>
        <meta property="og:description" content="A simple pasta recipe.">
      </head></html>
    HTML
    stub_request(:get, "http://example.com/recipe").to_return(status: 200, body: html)

    result = LinkFetcher.new.fetch("http://example.com/recipe")

    assert_equal "A simple pasta recipe.", result["description"]
  end

  test "follows redirects" do
    stub_request(:get, "http://example.com/old").to_return(status: 301, headers: { "Location" => "http://example.com/new" })
    stub_request(:get, "http://example.com/new").to_return(status: 200, body: "<title>New page</title>")

    result = LinkFetcher.new.fetch("http://example.com/old")

    assert_equal "New page", result["title"]
  end

  test "raises LinkFetchError on a non-success response" do
    stub_request(:get, "http://example.com/missing").to_return(status: 404)

    assert_raises(LinkFetchError) { LinkFetcher.new.fetch("http://example.com/missing") }
  end

  test "raises LinkFetchError on an unsupported URL scheme" do
    assert_raises(LinkFetchError) { LinkFetcher.new.fetch("ftp://example.com/file") }
  end
end
