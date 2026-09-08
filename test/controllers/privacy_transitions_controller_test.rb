require "test_helper"

class PrivacyTransitionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:one) }

  test "local to cloud consumes a capability and processes transferred text" do
    memo = memos(:local_voice)
    capability, token = TransferCapability.issue!(user: @user, memo: memo, direction: :to_cloud)

    assert_enqueued_with(job: CategorizeJob) do
      post "/privacy_transitions/to_cloud", params: { memo: { text_content: "private text", link_urls: [] } }, headers: { "Authorization" => "Bearer #{token}" }
    end
    assert_response :success
    memo.reload
    assert_equal "cloud", memo.privacy_mode
    assert_equal "private text", memo.text_content
    assert_not_nil capability.reload.used_at
  end

  test "cloud manifest then finalization removes sensitive content" do
    memo = memos(:cloud_text)
    _capability, token = TransferCapability.issue!(user: @user, memo: memo, direction: :to_local)
    post "/privacy_transitions/to_local_manifest", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
    finalization = JSON.parse(response.body).fetch("finalization_capability")

    post "/privacy_transitions/finalize_to_local", headers: { "Authorization" => "Bearer #{finalization}" }
    assert_response :success
    memo.reload
    assert_equal "local", memo.privacy_mode
    assert_nil memo.text_content
    assert_nil memo.summary
    assert_equal [], memo.link_urls
  end

  test "capabilities cannot be used in the wrong direction" do
    _capability, token = TransferCapability.issue!(user: @user, memo: memos(:local_voice), direction: :to_cloud)
    post "/privacy_transitions/to_local_manifest", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
  end

  test "local to cloud uploads attachments and infers a mixed content type" do
    memo = memos(:local_voice)
    _capability, token = TransferCapability.issue!(user: @user, memo: memo, direction: :to_cloud)
    image = fixture_file_upload("image_sample.png", "image/png")

    post "/privacy_transitions/to_cloud",
      params: { memo: { text_content: "private text", images: [ image ], image_descriptions: [ "a cat" ] } },
      headers: { "Authorization" => "Bearer #{token}" }

    assert_response :success
    memo.reload
    assert_equal "cloud", memo.privacy_mode
    assert_equal "mixed", memo.content_type
    assert memo.images.attached?
    assert_equal [ { "description" => "a cat" } ], memo.metadata["images"]
  end

  test "local to cloud rejects an already-cloud memo" do
    memo = memos(:cloud_text)
    _capability, token = TransferCapability.issue!(user: @user, memo: memo, direction: :to_cloud)

    post "/privacy_transitions/to_cloud", params: { memo: { text_content: "x" } },
      headers: { "Authorization" => "Bearer #{token}" }

    assert_response :conflict
  end

  test "a used capability cannot be replayed" do
    memo = memos(:local_voice)
    _capability, token = TransferCapability.issue!(user: @user, memo: memo, direction: :to_cloud)

    post "/privacy_transitions/to_cloud", params: { memo: { text_content: "first" } },
      headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success

    post "/privacy_transitions/to_cloud", params: { memo: { text_content: "second" } },
      headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
  end
end
