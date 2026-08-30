class FetchLinkJob < ApplicationJob
  queue_as :default

  include ExtractionFanIn

  # Cloud-mode link metadata fetch (spec section 5.C), Phase 6:
  # pending -> extracting -> fan-in to CategorizeJob. Fetches every URL in
  # `memo.link_urls` (decision 4: repeatable multi-URL input), storing
  # `{url, title, description}` per link in `metadata["links"]` (decision
  # 6) and appending "title: description" text into `text_content` (link
  # metadata IS the link memo's "extracted text", per spec section 4's
  # `text_content` description - unlike image descriptions, which are kept
  # out of `text_content` on purpose, see decision 7 / AnalyzeImageJob).
  #
  # NOTE: if one URL in a multi-URL memo fails to fetch, the whole job
  # fails (and the memo is marked `failed`) rather than partially saving
  # the URLs that succeeded before it - simplest correct behavior for this
  # phase; a partial-success/retry-per-URL design is a possible future
  # improvement, not attempted here.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud? && memo.link_urls.present?

    memo.update!(processing_status: :extracting)
    memo.broadcast_replace_to(memo)

    fetcher = LinkFetcher.new
    links_metadata = []
    text_chunks = []

    memo.link_urls.each do |url|
      result = fetcher.fetch(url)
      links_metadata << { "url" => url, "title" => result["title"], "description" => result["description"] }
      text_chunks << [ result["title"], result["description"] ].compact_blank.join(": ")
    end

    memo.update!(
      text_content: [ memo.text_content, *text_chunks ].compact_blank.join("\n"),
      metadata: memo.metadata.merge("links" => links_metadata)
    )
    memo.broadcast_replace_to(memo)

    finish_source!(memo, "link")
  rescue LinkFetchError => e
    fail_memo!(memo, e)
  end
end
