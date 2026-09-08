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
    assert_equal %w[pending transcribing categorizing generating_embedding done failed extracting],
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

  test "local memo is invalid if text_content is present (raw text must stay on device)" do
    memo = memos(:local_voice)
    memo.text_content = "transcript that must not leave the device"

    assert_not memo.valid?
    assert_includes memo.errors[:base].join, "must not store raw text content"
  end

  test "local memo is invalid if a generated summary is present" do
    memo = memos(:local_voice)
    memo.summary = "private source copied by model"

    assert_not memo.valid?
    assert_includes memo.errors[:base].join, "must not store generated summaries"
  end

  test "cloud memo can have text_content and summary" do
    memo = memos(:cloud_text)
    assert memo.valid?
  end

  test "accepts a well-formed client-supplied uuid on create (Phase 4 on-device bridge flow)" do
    uuid = SecureRandom.uuid
    memo = Memo.new(id: uuid, user: users(:one), content_type: :text, privacy_mode: :local)

    assert memo.valid?
    memo.save!
    assert_equal uuid, memo.id
  end

  test "malformed client-supplied id is silently cast to nil, gets a fresh server-generated uuid" do
    memo = Memo.new(id: "not-a-uuid", user: users(:one), content_type: :text, privacy_mode: :cloud)
    assert_nil memo.id

    memo.save!
    assert_match(/\A[0-9a-f-]{36}\z/, memo.id)
  end

  test "local memo is invalid if link_urls are present" do
    memo = memos(:local_voice)
    memo.link_urls = [ "https://example.com" ]

    assert_not memo.valid?
    assert_includes memo.errors[:base].join, "must not store link URLs"
  end

  test "expected_extraction_sources reflects attached content and link_urls" do
    memo = memos(:cloud_text)
    assert_equal [], memo.expected_extraction_sources

    memo.audio.attach(io: StringIO.new("a"), filename: "a.webm", content_type: "audio/webm")
    memo.images.attach(io: StringIO.new("b"), filename: "b.png", content_type: "image/png")
    memo.link_urls = [ "https://example.com" ]

    assert_equal %w[voice image link], memo.expected_extraction_sources
  end

  test "rejects a client-supplied id that collides with an existing memo" do
    taken_id = memos(:cloud_text).id
    memo = Memo.new(id: taken_id, user: users(:one), content_type: :text, privacy_mode: :cloud)

    assert_not memo.valid?
    assert_includes memo.errors[:id], "has already been taken"
  end

  test "rejects reuse of an id retained as a deletion tombstone" do
    user = users(:one)
    deleted_id = SecureRandom.uuid
    user.memo_deletions.create!(memo_id: deleted_id, deleted_at: Time.current)
    memo = Memo.new(id: deleted_id, user: user, content_type: :text, privacy_mode: :cloud)

    assert_not memo.valid?
    assert_includes memo.errors[:id], "has already been taken"
  end
end
