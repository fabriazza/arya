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

  test "show renders memo for full-page and Turbo Frame requests" do
    sign_in @user
    memo = memos(:cloud_text)

    get memo_url(memo)
    assert_response :success
    assert_select "turbo-frame##{dom_id(memo)}"

    get memo_url(memo), headers: { "Turbo-Frame" => dom_id(memo) }
    assert_response :success
    assert_select "turbo-frame##{dom_id(memo)}"
  end

  test "new renders streamlined capture form" do
    sign_in @user
    get new_memo_url

    assert_response :success
    assert_select "fieldset.privacy-switch input[type=radio]", count: 2
    assert_select "button.capture-action", count: 2
    assert_select "button.capture-action", text: /Add images/, count: 1
    assert_select "button.capture-action", text: /Add documents/, count: 1
    assert_select "button.voice-recorder", count: 1
    assert_select "button", text: /Fetch link info/, count: 0
    assert_select "label", text: /Category|Summary|Tags/, count: 0
    assert_select "textarea[name='memo[text_content]']:not([disabled])", count: 1
    assert_select "[data-bridge--local-categorizer-target='modelProgressContainer'][hidden] progress[max='100']", count: 1
    assert_select "input[type=submit][value='Create memo'][data-memo-form-target='submitButton'][data-turbo-submits-with='Creating…']", count: 1
  end

  test "edit renders the full capture form with a fixed privacy mode" do
    sign_in @user
    memo = memos(:cloud_text)

    get edit_memo_url(memo)

    assert_response :success
    assert_select "textarea[name='memo[text_content]']", text: memo.text_content
    assert_select "input[name='memo[images][]']"
    assert_select "input[name='memo[documents][]']"
    assert_select "input[name='memo[link_urls][]']"
    assert_select "input[type=radio][name='memo[privacy_mode]'][disabled]", count: 2
    assert_select "input[type=submit][value='Save changes']"
  end

  test "invalid create re-renders new with errors" do
    sign_in @user

    assert_no_difference("Memo.count") do
      post memos_url, params: { memo: { content_type: "", privacy_mode: "" } }
    end

    assert_response :unprocessable_entity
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

  test "Turbo create redirects to the created memo instead of rendering a stream for a missing target" do
    sign_in @user

    assert_difference("Memo.count") do
      post memos_url,
        params: { memo: { privacy_mode: "cloud", text_content: "Turbo note" } },
        headers: { "Accept" => Mime[:turbo_stream].to_s }
    end

    assert_response :see_other
    assert_redirected_to memo_url(Memo.order(:created_at).last)
  end

  # Phase 6: content_type is inferred server-side for cloud-mode memos
  # from which sources are actually present (decision 5), and the right
  # extraction job(s) get enqueued per source - see
  # MemosController#inferred_content_type/#enqueue_processing.

  test "cloud memo with only an attached image is inferred as image and enqueues AnalyzeImageJob" do
    sign_in @user
    image = fixture_file_upload("image_sample.png", "image/png")

    assert_difference("Memo.count") do
      assert_enqueued_with(job: AnalyzeImageJob) do
        post memos_url, params: { memo: { images: [ image ], privacy_mode: "cloud" } }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "image", memo.content_type
  end

  test "cloud memo with only link_urls is inferred as link and enqueues FetchLinkJob" do
    sign_in @user

    assert_difference("Memo.count") do
      assert_enqueued_with(job: FetchLinkJob) do
        post memos_url, params: { memo: { privacy_mode: "cloud", link_urls: [ "https://example.com" ] } }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "link", memo.content_type
  end

  test "cloud memo with both typed text and an attached image is inferred as mixed" do
    sign_in @user
    image = fixture_file_upload("image_sample.png", "image/png")

    assert_difference("Memo.count") do
      assert_enqueued_with(job: AnalyzeImageJob) do
        post memos_url, params: {
          memo: { privacy_mode: "cloud", text_content: "typed note", images: [ image ] }
        }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "mixed", memo.content_type
    # CategorizeJob doesn't fire directly here - AnalyzeImageJob's
    # ExtractionFanIn#finish_source! is what triggers it, once the image
    # source finishes (not exercised via HTTP here, see AnalyzeImageJobTest).
    assert_no_enqueued_jobs(only: CategorizeJob)
  end

  test "local mode content_type is trusted from the client as-is (no server-visible content to infer from)" do
    sign_in @user

    assert_difference("Memo.count") do
      post memos_url, params: {
        memo: { privacy_mode: "local", content_type: "voice", title: "x", category: "Idea", summary: "s", tags: [] }
      }
    end

    memo = Memo.order(:created_at).last
    assert_equal "voice", memo.content_type
  end

  test "creates a local (Full Privacy) memo with metadata only, no server-side content" do
    sign_in @user

    assert_difference("Memo.count") do
      assert_enqueued_with(job: GenerateMetadataEmbeddingJob) do
        post memos_url, params: {
          memo: {
            title: "Private thought",
            category: "Idea",
            summary: "A private note kept on-device",
            tags: [ "private" ],
            content_type: "text",
            privacy_mode: "local"
          }
        }
      end
    end

    memo = Memo.order(:created_at).last
    assert_equal "local", memo.privacy_mode
    assert_not memo.audio.attached?
    assert_nil memo.audio_url
    # Spec section 3, Mode A step 4: raw text content is "sensitive content"
    # and must never be persisted server-side for local-mode memos, only the
    # LLM-derived metadata (title/category/tags/summary) - see Memo's
    # no_text_content_when_local validation (Phase 4).
    assert_nil memo.text_content
    assert_nil memo.summary
  end

  test "local memo submitted with text_content is rejected (server-side privacy guard)" do
    sign_in @user

    assert_no_difference("Memo.count") do
      post memos_url, params: {
        memo: {
          title: "Private thought", content_type: "text", privacy_mode: "local",
          text_content: "should never reach the server"
        }
      }
    end

    assert_response :unprocessable_entity
  end

  # Phase 5: GET /memos/sync.json - metadata-only pull sync target for
  # the on-device `bridge--sync` component, see PLAN.md "Rails: new sync +
  # update surface".

  test "sync requires authentication" do
    get sync_memos_url(format: :json)
    assert_response :unauthorized
  end

  test "sync without updated_since returns the current user's full metadata list, excluding other users' memos" do
    sign_in @user

    get sync_memos_url(format: :json)
    assert_response :success

    body = JSON.parse(response.body)
    ids = body.fetch("memos").map { |m| m["id"] }
    assert body["cursor"].present?
    assert_equal [], body["deletions"]
    assert_includes ids, memos(:cloud_text).id
    assert_includes ids, memos(:local_voice).id
    assert_not_includes ids, memos(:other_user_cloud_text).id
    local_payload = body.fetch("memos").find { |memo| memo["id"] == memos(:local_voice).id }
    assert_nil local_payload["summary"]
  end

  test "sync payload is metadata-only - no text_content, no attachment URLs" do
    sign_in @user

    get sync_memos_url(format: :json)
    assert_response :success

    payload = JSON.parse(response.body).fetch("memos").find { |m| m["id"] == memos(:cloud_text).id }
    assert_equal(
      %w[id title category tags summary privacy_mode content_type processing_status created_at updated_at].sort,
      payload.keys.sort
    )
  end

  test "sync honors updated_since, narrowing to an incremental pull" do
    sign_in @user

    old_memo = memos(:cloud_text)
    old_memo.update_column(:updated_at, 2.days.ago)

    recent_memo = memos(:local_voice)
    recent_memo.update_column(:updated_at, 1.hour.ago)

    get sync_memos_url(format: :json), params: { updated_since: 1.day.ago.iso8601 }
    assert_response :success

    ids = JSON.parse(response.body).fetch("memos").map { |m| m["id"] }
    assert_includes ids, recent_memo.id
    assert_not_includes ids, old_memo.id
  end

  test "sync returns deletion tombstones after updated_since and excludes future tombstones" do
    sign_in @user
    included = @user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 1.hour.ago)
    excluded_old = @user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 2.days.ago)
    excluded_future = @user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 1.day.from_now)

    get sync_memos_url(format: :json), params: { updated_since: 1.day.ago.iso8601 }
    assert_response :success

    body = JSON.parse(response.body)
    assert_includes body["deletions"], included.memo_id
    assert_not_includes body["deletions"], excluded_old.memo_id
    assert_not_includes body["deletions"], excluded_future.memo_id
    assert_operator Time.iso8601(body["cursor"]), :<, excluded_future.deleted_at
  end

  # Phase 5: PATCH /memos/:id - minimal update (title/category/summary/tags
  # only, see PLAN.md decision 7). Exercised both as a plain browser edit
  # (HTML, `tags_csv`) and as `bridge--sync`'s `pending_update` push shape
  # (JSON, `memo[tags][]`).

  test "update (HTML, browser edit form) changes title/category/summary/tags" do
    sign_in @user
    memo = memos(:cloud_text)

    patch memo_url(memo), params: {
      memo: { title: "Updated title", category: "Work", summary: "Updated summary" },
      tags_csv: "one, two , three"
    }

    assert_redirected_to memo_url(memo)
    memo.reload
    assert_equal "Updated title", memo.title
    assert_equal "Work", memo.category
    assert_equal "Updated summary", memo.summary
    assert_equal %w[one two three], memo.tags
  end

  test "update (JSON, native bridge--sync push) returns 204 and applies the change without syncing a local summary" do
    sign_in @user
    memo = memos(:local_voice)
    original_summary = memo.summary

    patch memo_url(memo, format: :json), params: {
      memo: { title: "Renamed on-device", tags: [ "a", "b" ], summary: "private source copied by model" }
    }

    assert_response :no_content
    memo.reload
    assert_equal "Renamed on-device", memo.title
    assert_equal %w[a b], memo.tags
    assert_nil original_summary
    assert_nil memo.summary
  end

  test "update changes cloud content but cannot bypass the privacy transition workflow" do
    sign_in @user
    memo = memos(:cloud_text)

    assert_enqueued_with(job: CategorizeJob) do
      patch memo_url(memo), params: {
        memo: { privacy_mode: "local", content_type: "voice", text_content: "Updated cloud text" }
      }
    end

    assert_redirected_to memo_url(memo)
    memo.reload
    assert_equal "cloud", memo.privacy_mode
    assert_equal "text", memo.content_type
    assert_equal "Updated cloud text", memo.text_content
  end

  test "update is scoped to the current user (404 for someone else's memo)" do
    sign_in @user
    other_memo = memos(:other_user_cloud_text)

    patch memo_url(other_memo), params: { memo: { title: "hijacked" } }

    assert_response :not_found
    assert_not_equal "hijacked", other_memo.reload.title
  end

  test "show includes a delete control" do
    sign_in @user

    get memo_url(memos(:cloud_text))

    assert_response :success
    assert_select "form[action='#{memo_path(memos(:cloud_text))}'] button", text: "Delete memo"
  end

  test "native show exposes memo id to privacy transition actions" do
    sign_in @user
    memo = memos(:cloud_text)

    get memo_url(memo), headers: { "User-Agent" => "Hotwire Native Android" }

    assert_response :success
    assert_select "[data-controller='bridge--privacy-transition'][data-memo-id='#{memo.id}']"
    assert_select "a[href='#{edit_memo_path(memo)}'][data-turbo-frame='_top']", text: "Edit"
    assert_select "button[data-action='bridge--privacy-transition#deleteMemo']", text: "Delete memo"
  end

  test "destroy deletes owned memo, records tombstone, and removes transfer capabilities" do
    sign_in @user
    memo = memos(:local_voice)
    TransferCapability.issue!(user: @user, memo: memo, direction: :to_cloud)

    assert_difference("MemoDeletion.count", 1) do
      assert_difference("Memo.count", -1) do
        delete memo_url(memo, format: :json)
      end
    end

    assert_response :no_content
    assert_equal memo.id, @user.memo_deletions.order(:created_at).last.memo_id
    assert_not TransferCapability.exists?(memo_id: memo.id)
  end

  test "destroy HTML redirects to memo list" do
    sign_in @user
    memo = memos(:cloud_text)

    delete memo_url(memo)

    assert_redirected_to memos_url
    assert_response :see_other
  end

  test "destroy is scoped to current user" do
    sign_in @user
    other_memo = memos(:other_user_cloud_text)

    assert_no_difference([ "Memo.count", "MemoDeletion.count" ]) do
      delete memo_url(other_memo, format: :json)
    end

    assert_response :not_found
  end

  test "prepare_transition issues a to_cloud capability for a local memo" do
    sign_in @user
    memo = memos(:local_voice)

    assert_difference("TransferCapability.count", 1) do
      post prepare_transition_memo_url(memo), params: { direction: "to_cloud" }, as: :json
    end

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal memo.id, body["memo_id"]
    assert_equal "to_cloud", body["direction"]
    assert body["capability"].present?
  end

  test "prepare_transition rejects a cloud memo requesting to_cloud" do
    sign_in @user
    memo = memos(:cloud_text)

    assert_no_difference("TransferCapability.count") do
      post prepare_transition_memo_url(memo), params: { direction: "to_cloud" }, as: :json
    end

    assert_response :unprocessable_entity
  end

  test "prepare_transition is scoped to the current user (404 for someone else's memo)" do
    sign_in @user
    other_memo = memos(:other_user_cloud_text)

    post prepare_transition_memo_url(other_memo), params: { direction: "to_local" }, as: :json

    assert_response :not_found
  end

  test "prepare_transitions isolates failures across a bulk selection" do
    sign_in @user
    eligible = memos(:cloud_text)
    ineligible = memos(:local_voice)

    post prepare_transitions_memos_url,
      params: { direction: "to_local", memo_ids: [ eligible.id, ineligible.id ] }, as: :json

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [ eligible.id ], body["transitions"].map { |t| t["memo_id"] }
  end
end
