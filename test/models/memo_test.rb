require "test_helper"

class MemoTest < ActiveSupport::TestCase
  test "valid with required fields" do
    memo = Memo.new(user: users(:one), content_type: :text, privacy_mode: :cloud)
    assert memo.valid?
  end

  test "belongs to a user" do
    memo = memos(:cloud_text)
    assert_equal users(:one), memo.user
  end

  test "content_type enum exposes the spec's content types" do
    assert_equal %w[voice text link image document mixed], Memo.content_types.keys
  end

  test "privacy_mode enum exposes local and cloud" do
    assert_equal %w[local cloud], Memo.privacy_modes.keys
  end

  test "processing_status enum exposes the Phase 3 cloud job pipeline states" do
    assert_equal %w[pending transcribing categorizing generating_embedding done failed],
      Memo.processing_statuses.keys
  end

  test "processing_status defaults to pending" do
    memo = Memo.new(user: users(:one), content_type: :text, privacy_mode: :cloud)
    assert memo.pending?
  end

  test "embedding column does not collide with the processing_status enum" do
    memo = memos(:cloud_text)
    assert_nil memo.embedding
    memo.update!(embedding: Array.new(1536) { 0.1 }, processing_status: :generating_embedding)
    assert memo.generating_embedding?
    assert_equal 1536, memo.reload.embedding.length
  end

  test "nearest_neighbors is available via has_neighbors :embedding" do
    memo = memos(:cloud_text)
    memo.update!(embedding: Array.new(1536) { 0.1 })
    assert_respond_to Memo, :nearest_neighbors
    assert_respond_to memo, :nearest_neighbors
  end

  test "local memo is invalid if audio is attached (raw content must stay on device)" do
    memo = memos(:local_voice)
    memo.audio.attach(
      io: StringIO.new("fake audio"), filename: "memo.webm", content_type: "audio/webm"
    )

    assert_not memo.valid?
    assert_includes memo.errors[:base].join, "must not store raw content"
  end

  test "local memo is invalid if images are attached" do
    memo = memos(:local_voice)
    memo.images.attach(
      io: StringIO.new("fake image"), filename: "a.png", content_type: "image/png"
    )

    assert_not memo.valid?
  end

  test "cloud memo can have attachments" do
    memo = memos(:cloud_text)
    memo.audio.attach(
      io: StringIO.new("fake audio"), filename: "memo.webm", content_type: "audio/webm"
    )

    assert memo.valid?
  end

  test "refresh_attachment_urls populates audio_url for cloud memos" do
    memo = memos(:cloud_text)
    memo.audio.attach(
      io: StringIO.new("fake audio"), filename: "memo.webm", content_type: "audio/webm"
    )
    memo.save!

    assert_not_nil memo.reload.audio_url
  end

  test "refresh_attachment_urls is a no-op for local memos" do
    memo = memos(:local_voice)
    memo.save!

    assert_nil memo.reload.audio_url
  end
end
