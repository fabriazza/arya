require "test_helper"

class GenerateMetadataEmbeddingJobTest < ActiveJob::TestCase
  setup do
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown { RubyLLM.config.openai_api_key = @previous_key }

  test "embeds Full Privacy metadata without changing processing status" do
    memo = memos(:local_voice)
    vector = Array.new(1536, 0.01)
    stub_request(:post, "https://api.openai.com/v1/embeddings")
      .with { |request| JSON.parse(request.body)["input"].include?("Private idea") }
      .to_return(status: 200, body: { data: [ { embedding: vector } ] }.to_json,
        headers: { "Content-Type" => "application/json" })

    assert_no_changes -> { memo.reload.processing_status } do
      GenerateMetadataEmbeddingJob.perform_now(memo.id)
    end

    assert_in_delta 0.01, memo.reload.embedding.first, 0.0001
  end

  test "ignores cloud memo" do
    memo = memos(:cloud_text)
    GenerateMetadataEmbeddingJob.perform_now(memo.id)
    assert_not_requested :post, "https://api.openai.com/v1/embeddings"
  end
end
