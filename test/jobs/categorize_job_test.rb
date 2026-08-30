require "test_helper"

class CategorizeJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update!(processing_status: :pending)
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "sets title/category/tags/summary and enqueues GenerateEmbeddingJob on success" do
    result_payload = {
      title: "Grocery run",
      category: "Personal",
      tags: [ "food" ],
      summary: "A short grocery list."
    }
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: {
        choices: [ { message: { role: "assistant", content: result_payload.to_json } } ]
      }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_enqueued_with(job: GenerateEmbeddingJob, args: [ @memo.id ]) do
      CategorizeJob.perform_now(@memo.id)
    end

    @memo.reload
    assert_equal "Grocery run", @memo.title
    assert_equal "Personal", @memo.category
    assert_equal [ "food" ], @memo.tags
    assert_equal "A short grocery list.", @memo.summary
  end

  test "marks the memo failed and does not enqueue GenerateEmbeddingJob on API error" do
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(status: 401, body: "{}")

    assert_no_enqueued_jobs do
      CategorizeJob.perform_now(@memo.id)
    end

    @memo.reload
    assert @memo.failed?
    assert @memo.metadata["error"].present?
  end

  test "is a no-op when text_content is blank" do
    @memo.update_column(:text_content, nil)

    assert_no_enqueued_jobs do
      CategorizeJob.perform_now(@memo.id)
    end

    assert_equal "pending", @memo.reload.processing_status
  end

  test "is a no-op for local-mode memos" do
    @memo.update_column(:privacy_mode, Memo.privacy_modes[:local])

    assert_no_enqueued_jobs do
      CategorizeJob.perform_now(@memo.id)
    end

    assert_equal "pending", @memo.reload.processing_status
  end

  # Phase 6 decision 7: image descriptions are a separate signal from
  # text_content - CategorizeJob must still fold them into the model
  # input (labeled, not merged into text_content itself) so an image-only
  # memo with zero OCR text still gets categorized.
  test "categorizes from an image description alone when text_content is blank" do
    @memo.update_columns(text_content: nil, metadata: { "images" => [ { "description" => "a cat sitting on a windowsill" } ] })

    result_payload = { title: "Cat photo", category: "Personal", tags: [ "cat" ], summary: "A cat." }
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: { choices: [ { message: { role: "assistant", content: result_payload.to_json } } ] }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_enqueued_with(job: GenerateEmbeddingJob, args: [ @memo.id ]) do
      CategorizeJob.perform_now(@memo.id)
    end

    assert_equal "Cat photo", @memo.reload.title
  end
end
