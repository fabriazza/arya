require "test_helper"

class CategorizerTest < ActiveSupport::TestCase
  setup do
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "returns parsed title/category/tags/summary on success" do
    result_payload = {
      title: "Tuscany wine trip",
      category: "Travel",
      tags: [ "wine", "tuscany" ],
      summary: "Notes about a wine trip to Tuscany."
    }

    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: {
        id: "chatcmpl-123",
        model: "gpt-4o-mini",
        choices: [ { message: { role: "assistant", content: result_payload.to_json } } ],
        usage: { prompt_tokens: 10, completion_tokens: 10 }
      }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    result = Categorizer.new.categorize("Some notes about Tuscany wine tasting")

    assert_equal "Tuscany wine trip", result["title"]
    assert_equal "Travel", result["category"]
    assert_equal [ "wine", "tuscany" ], result["tags"]
    assert_equal "Notes about a wine trip to Tuscany.", result["summary"]
  end

  test "raises CategorizationError when text is blank" do
    error = assert_raises(CategorizationError) { Categorizer.new.categorize("") }
    assert_match(/blank/, error.message)
  end

  test "raises CategorizationError on a provider error response" do
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 401,
      body: { error: { message: "Invalid API key" } }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    assert_raises(CategorizationError) do
      Categorizer.new.categorize("Some text")
    end
  end
end
