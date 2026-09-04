require "test_helper"

class SearchControllerTest < ActionDispatch::IntegrationTest
  setup do
    @previous_key = RubyLLM.config.openai_api_key
    @previous_groq_key = ENV["GROQ_API_KEY"]
    RubyLLM.config.openai_api_key = "test-openai-key"
    ENV["GROQ_API_KEY"] = "test-groq-key"
    @user = users(:one)
    @cloud = memos(:cloud_text)
    @local = memos(:local_voice)
    @cloud.update_column(:embedding, Array.new(1536, 0.0).tap { |v| v[0] = 1.0 })
    @local.update_column(:embedding, Array.new(1536, 0.0).tap { |v| v[1] = 1.0 })
    memos(:other_user_cloud_text).update_column(:embedding, Array.new(1536, 0.0).tap { |v| v[0] = 1.0 })
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
    ENV["GROQ_API_KEY"] = @previous_groq_key
  end

  test "search page uses one-box all-memo UX without mode selectors" do
    sign_in @user
    get search_url
    assert_response :success
    assert_select "input[type=search]", count: 1
    assert_select "select", count: 0
    assert_select "[data-controller='bridge--semantic-search']", count: 1
    assert_includes response.body, "checks every memo automatically"
  end

  test "requires authentication" do
    get search_results_url, params: { q: "groceries" }, as: :json
    assert_response :unauthorized
  end

  test "searches owned cloud and Full Privacy vectors but not another user" do
    sign_in @user
    stub_embedding(Array.new(1536, 0.0).tap { |v| v[0] = 1.0 })

    get search_results_url, params: { q: "groceries" }, as: :json

    assert_response :success
    results = response.parsed_body.fetch("results")
    ids = results.pluck("id")
    assert_includes ids, @cloud.id
    assert_includes ids, @local.id
    assert_not_includes ids, memos(:other_user_cloud_text).id
    assert_equal @cloud.id, ids.first
    local = results.find { |result| result["id"] == @local.id }
    assert_equal "local", local["privacy_mode"]
    assert_not local.key?("text_content")
  end

  test "rejects blank and oversized queries" do
    sign_in @user
    get search_results_url, params: { q: "  " }, as: :json
    assert_response :bad_request
    get search_results_url, params: { q: "x" * 501 }, as: :json
    assert_response :bad_request
  end

  test "provider error is returned without leaking exception page" do
    sign_in @user
    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(status: 401, body: "{}")
    get search_results_url, params: { q: "travel" }, as: :json
    assert_response :bad_gateway
    assert response.parsed_body["error"].present?
  end

  test "browser voice transcription uses ephemeral upload" do
    sign_in @user
    stub_request(:post, "https://api.groq.com/openai/v1/audio/transcriptions").to_return(
      status: 200, body: { text: "find my recipes" }.to_json,
      headers: { "Content-Type" => "application/json" }
    )
    audio = Rack::Test::UploadedFile.new(Rails.root.join("test_fixtures/on_device/speech_sample.wav"), "audio/wav")

    assert_no_difference([ "Memo.count", "ActiveStorage::Blob.count" ]) do
      post search_transcribe_url, params: { audio: audio }, headers: { "Accept" => "application/json" }
    end

    assert_response :success
    assert_equal "find my recipes", response.parsed_body["transcript"]
  end

  private

  def stub_embedding(vector)
    stub_request(:post, "https://api.openai.com/v1/embeddings").to_return(
      status: 200,
      body: { data: [ { embedding: vector } ], model: "text-embedding-3-small", usage: {} }.to_json,
      headers: { "Content-Type" => "application/json" }
    )
  end
end
