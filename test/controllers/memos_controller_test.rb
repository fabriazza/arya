require "test_helper"

class MemosControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
  end

  test "redirects to sign in when not authenticated" do
    get memos_url
    assert_redirected_to new_user_session_path
  end

  test "index lists only the current user's memos" do
    sign_in @user
    get memos_url
    assert_response :success
  end

  test "creates a cloud memo with an uploaded audio blob" do
    sign_in @user
    audio = fixture_file_upload("test_audio.webm", "audio/webm")

    assert_difference("Memo.count") do
      assert_enqueued_with(job: TranscribeJob) do
        post memos_url, params: {
          memo: { audio: audio, title: "Voice idea", content_type: "voice", privacy_mode: "cloud" }
        }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "cloud", memo.privacy_mode
    assert memo.audio.attached?
    assert_not_nil memo.audio_url
    assert_redirected_to memo_url(memo)
  end

  test "creates a cloud text memo and enqueues CategorizeJob directly (no transcription needed)" do
    sign_in @user

    assert_difference("Memo.count") do
      assert_enqueued_with(job: CategorizeJob) do
        post memos_url, params: {
          memo: {
            title: "Cloud note", content_type: "text", privacy_mode: "cloud",
            text_content: "already typed text"
          }
        }
      end
    end
  end

  test "creates a local (Full Privacy) memo with metadata only, no server-side content" do
    sign_in @user

    assert_difference("Memo.count") do
      assert_no_enqueued_jobs do
        post memos_url, params: {
          memo: {
            title: "Private thought",
            content_type: "text",
            privacy_mode: "local",
            text_content: "kept on device"
          }
        }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "local", memo.privacy_mode
    assert_not memo.audio.attached?
    assert_nil memo.audio_url
  end
end
