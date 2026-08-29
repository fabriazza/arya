require "test_helper"

class TranscribeJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update!(content_type: :voice, privacy_mode: :cloud, processing_status: :pending)
    @memo.audio.attach(
      io: StringIO.new("fake audio"), filename: "memo.webm", content_type: "audio/webm"
    )
    @previous_key = ENV["GROQ_API_KEY"]
    ENV["GROQ_API_KEY"] = "test-groq-key"
  end

  teardown do
    ENV["GROQ_API_KEY"] = @previous_key
  end

  test "sets text_content and enqueues CategorizeJob on success" do
    stub_request(:post, GroqTranscriptionClient::ENDPOINT)
      .to_return(status: 200, body: { text: "a transcript" }.to_json, headers: { "Content-Type" => "application/json" })

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      TranscribeJob.perform_now(@memo.id)
    end

    @memo.reload
    assert_equal "a transcript", @memo.text_content
    assert_equal "transcribing", @memo.processing_status
  end

  test "marks the memo failed and does not enqueue CategorizeJob on API error" do
    ENV["GROQ_API_KEY"] = nil

    assert_no_enqueued_jobs do
      TranscribeJob.perform_now(@memo.id)
    end

    @memo.reload
    assert @memo.failed?
    assert_match(/GROQ_API_KEY/, @memo.metadata["error"])
  end

  test "is a no-op for local-mode memos" do
    @memo.update_column(:privacy_mode, Memo.privacy_modes[:local])

    assert_no_enqueued_jobs do
      TranscribeJob.perform_now(@memo.id)
    end

    assert_equal "pending", @memo.reload.processing_status
  end
end
