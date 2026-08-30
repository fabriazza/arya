require "test_helper"

class GenerateEmbeddingJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update!(processing_status: :pending, summary: "A summary", tags: [ "food" ])
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "sets the embedding and marks the memo done on success" do
    vector = Array.new(1536) { 0.001 }
    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(
      status: 200,
      body: { data: [ { embedding: vector } ] }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    GenerateEmbeddingJob.perform_now(@memo.id)

    @memo.reload
    assert @memo.done?
    assert_in_delta vector.first, @memo.embedding.first, 0.0001
  end

  test "marks the memo failed on API error" do
    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(status: 401, body: "{}")

    GenerateEmbeddingJob.perform_now(@memo.id)

    @memo.reload
    assert @memo.failed?
    assert @memo.metadata["error"].present?
  end

  test "is a no-op for local-mode memos" do
    @memo.update_column(:privacy_mode, Memo.privacy_modes[:local])

    GenerateEmbeddingJob.perform_now(@memo.id)

    assert_equal "pending", @memo.reload.processing_status
  end

  # Phase 6 decision 7: image descriptions must feed the embedding input
  # too, so an image-only memo with no OCR text is still searchable by
  # meaning once Phase 8 ships search.
  test "embedding input includes image descriptions from metadata" do
    @memo.update_columns(metadata: { "images" => [ { "description" => "a cat sitting on a windowsill" } ] })
    vector = Array.new(1536) { 0.001 }

    stub_request(:post, "https://api.openai.com/v1/embeddings")
      .with { |req| JSON.parse(req.body)["input"].include?("cat sitting on a windowsill") }
      .to_return(
        status: 200,
        body: { data: [ { embedding: vector } ] }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    GenerateEmbeddingJob.perform_now(@memo.id)

    assert @memo.reload.done?
  end
end
