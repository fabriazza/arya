require "test_helper"

class ImageAnalyzerTest < ActiveSupport::TestCase
  setup do
    @previous_key = RubyLLM.config.openai_api_key
    RubyLLM.config.openai_api_key = "test-openai-key"
    @image = ActiveStorage::Blob.create_and_upload!(
      io: File.open(Rails.root.join("test/fixtures/files/image_sample.png")),
      filename: "image_sample.png", content_type: "image/png"
    )
  end

  teardown do
    RubyLLM.config.openai_api_key = @previous_key
  end

  test "returns distinct ocr_text and description fields on success" do
    result_payload = { ocr_text: "Team meeting notes", description: "A photo of a printed document" }
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(
      status: 200,
      body: { choices: [ { message: { role: "assistant", content: result_payload.to_json } } ] }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    result = ImageAnalyzer.new.analyze(@image)

    assert_equal "Team meeting notes", result["ocr_text"]
    assert_equal "A photo of a printed document", result["description"]
  end

  test "raises ImageAnalysisError on a provider error response" do
    stub_request(:post, "https://api.openai.com/v1/chat/completions").to_return(status: 401, body: "{}")

    assert_raises(ImageAnalysisError) { ImageAnalyzer.new.analyze(@image) }
  end
end
