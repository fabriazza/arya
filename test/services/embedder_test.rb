require "test_helper"

class EmbedderTest < ActiveSupport::TestCase
  setup do
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "returns a flat embedding vector on success" do
    vector = Array.new(1536) { 0.001 }

    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(
      status: 200,
      body: {
        data: [ { embedding: vector } ],
        model: "text-embedding-3-small",
        usage: { prompt_tokens: 5, total_tokens: 5 }
      }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    result = Embedder.new.embed("some text")

    assert_equal 1536, result.length
    assert_equal vector, result
  end

  test "raises EmbeddingError when text is blank" do
    error = assert_raises(EmbeddingError) { Embedder.new.embed("") }
    assert_match(/blank/, error.message)
  end

  test "raises EmbeddingError on a provider error response" do
    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(
      status: 401,
      body: { error: { message: "Invalid API key" } }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_raises(EmbeddingError) do
      Embedder.new.embed("some text")
    end
  end
end
