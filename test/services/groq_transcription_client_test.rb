require "test_helper"

class GroqTranscriptionClientTest < ActiveSupport::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.audio.attach(
      io: StringIO.new("fake audio"), filename: "memo.webm", content_type: "audio/webm"
    )
    @previous_key = ENV["GROQ_API_KEY"]
    ENV["GROQ_API_KEY"] = "test-groq-key"
  end

  teardown do
    ENV["GROQ_API_KEY"] = @previous_key
  end

  test "returns transcribed text on success" do
    stub_request(:post, GroqTranscriptionClient::ENDPOINT)
      .to_return(status: 200, body: { text: "hello from groq" }.to_json, headers: { "Content-Type" => "application/json" })

    text = GroqTranscriptionClient.new.transcribe(@memo)

    assert_equal "hello from groq", text
  end

  test "raises TranscriptionError when GROQ_API_KEY is not set" do
    ENV["GROQ_API_KEY"] = nil

    error = assert_raises(TranscriptionError) do
      GroqTranscriptionClient.new.transcribe(@memo)
    end
    assert_match(/GROQ_API_KEY/, error.message)
  end

  test "raises TranscriptionError when memo has no attached audio" do
    memo = Memo.new(user: users(:one), content_type: :voice, privacy_mode: :cloud)

    error = assert_raises(TranscriptionError) do
      GroqTranscriptionClient.new.transcribe(memo)
    end
    assert_match(/no attached audio/, error.message)
  end

  test "raises TranscriptionError on a non-success HTTP response" do
    stub_request(:post, GroqTranscriptionClient::ENDPOINT)
      .to_return(status: 401, body: { error: "invalid_api_key" }.to_json)

    error = assert_raises(TranscriptionError) do
      GroqTranscriptionClient.new.transcribe(@memo)
    end
    assert_match(/401/, error.message)
  end
end
