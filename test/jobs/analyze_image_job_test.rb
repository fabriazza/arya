require "test_helper"

class AnalyzeImageJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update_columns(text_content: nil)
    @memo.update!(processing_status: :pending)
    @memo.images.attach(
      io: File.open(Rails.root.join("test/fixtures/files/image_sample.png")),
      filename: "image_sample.png", content_type: "image/png"
    )
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "appends ocr_text to text_content, description to metadata (kept separate), and enqueues CategorizeJob" do
    result_payload = { ocr_text: "Team meeting notes", description: "A photo of a cat" }
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: { choices: [ { message: { role: "assistant", content: result_payload.to_json } } ] }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      AnalyzeImageJob.perform_now(@memo.id)
    end

    @memo.reload
    assert_equal "Team meeting notes", @memo.text_content
    assert_equal "A photo of a cat", @memo.metadata["images"].first["description"]
    # Phase 6 decision 7: the description must never end up in text_content.
    assert_not_includes @memo.text_content, "cat"
  end

  test "still enqueues CategorizeJob when ocr_text is empty but description is present (e.g. a photo of a cat)" do
    result_payload = { ocr_text: "", description: "A cat sitting on a windowsill" }
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: { choices: [ { message: { role: "assistant", content: result_payload.to_json } } ] }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      AnalyzeImageJob.perform_now(@memo.id)
    end

    @memo.reload
    assert @memo.text_content.blank?
    assert_equal "A cat sitting on a windowsill", @memo.metadata["images"].first["description"]
  end

  test "marks the memo failed on a provider error" do
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(status: 401, body: "{}")

    assert_no_enqueued_jobs { AnalyzeImageJob.perform_now(@memo.id) }

    @memo.reload
    assert @memo.failed?
  end

  test "is a no-op when there are no attached images" do
    @memo.images.purge

    assert_no_enqueued_jobs { AnalyzeImageJob.perform_now(@memo.id) }
  end
end
