require "test_helper"

class FetchLinkJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update_columns(text_content: nil, link_urls: [ "http://example.com/wine" ])
    @memo.update!(processing_status: :pending)
  end

  test "fetches metadata, appends to text_content/metadata, and enqueues CategorizeJob" do
    html = '<title>Tuscany Wine Guide</title><meta name="description" content="A guide to Tuscan wineries.">'
    stub_request(:get, "http://example.com/wine").to_return(status: 200, body: html)

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      FetchLinkJob.perform_now(@memo.id)
    end

    @memo.reload
    assert_match(/Tuscany Wine Guide/, @memo.text_content)
    assert_equal "http://example.com/wine", @memo.metadata["links"].first["url"]
    assert_equal "A guide to Tuscan wineries.", @memo.metadata["links"].first["description"]
  end

  test "marks the memo failed on a fetch error" do
    stub_request(:get, "http://example.com/wine").to_return(status: 404)

    assert_no_enqueued_jobs do
      FetchLinkJob.perform_now(@memo.id)
    end

    @memo.reload
    assert @memo.failed?
    assert @memo.metadata["error"].present?
  end

  test "is a no-op when there are no link_urls" do
    @memo.update_columns(link_urls: [])

    assert_no_enqueued_jobs { FetchLinkJob.perform_now(@memo.id) }

    assert_equal "pending", @memo.reload.processing_status
  end

  test "is a no-op for local-mode memos" do
    @memo.update_columns(privacy_mode: Memo.privacy_modes[:local])

    assert_no_enqueued_jobs { FetchLinkJob.perform_now(@memo.id) }
  end
end
