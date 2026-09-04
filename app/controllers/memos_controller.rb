class MemosController < ApplicationController
  before_action :set_memo, only: %i[show edit update destroy prepare_transition]

  def index
    @memos = current_user.memos.order(created_at: :desc)
  end

  def show
  end

  # Phase 5: metadata-only pull sync target for the on-device `bridge--sync`
  # component (see PLAN.md "Rails: new sync + update surface"). Returns
  # only the fields the spec's local SQLite schema mirrors - no
  # `text_content`, no attachment URLs - matching the same privacy-
  # conscious shape `no_text_content_when_local`/`no_attachments_when_local`
  # enforce elsewhere. `updated_since` (ISO8601) narrows to an incremental
  # sync; omit it for a full pull.
  def sync
    updated_since = parse_updated_since if params[:updated_since].present?
    @sync_cursor = Time.current
    @memos = current_user.memos.where(updated_at: ..@sync_cursor).order(:updated_at)
    @memos = @memos.where("updated_at > ?", updated_since) if updated_since
    @deletions = current_user.memo_deletions.through(@sync_cursor).order(:deleted_at)
    @deletions = @deletions.after(updated_since) if updated_since

    render formats: :json
  end

  def prepare_transition
    render json: prepare_transition_for(@memo, params.require(:direction))
  rescue ActionController::ParameterMissing, ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def prepare_transitions
    direction = params.require(:direction)
    ids = Array(params[:memo_ids]).uniq
    render json: {
      transitions: current_user.memos.where(id: ids).filter_map do |memo|
        prepare_transition_for(memo, direction)
      rescue ArgumentError
        nil
      end
    }
  rescue ActionController::ParameterMissing => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def edit
  end

  def new
    @memo = current_user.memos.build(privacy_mode: :cloud, content_type: :voice)
  end

  def create
    @memo = current_user.memos.build(memo_params)
    # Phase 6 decision 5: content_type is no longer trusted from the client
    # for cloud-mode memos - it's inferred here from which content sources
    # are actually present in the request (exactly one -> that type, more
    # than one -> mixed). Local-mode memos have no server-visible content
    # to infer from (by design - the raw content stays on-device), so
    # their client-submitted content_type (computed client-side by
    # local_categorizer_controller.js, mirroring this same logic) is kept
    # as-is, same as before this phase.
    @memo.content_type = inferred_content_type if @memo.cloud?

    respond_to do |format|
      if @memo.save
        attach_content(@memo)
        enqueue_processing(@memo)
        format.html { redirect_to @memo, notice: "Memo was successfully created." }
        format.turbo_stream
        format.json { head :created, location: @memo }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @memo.errors, status: :unprocessable_entity }
      end
    end
  end

  # Phase 5: minimal edit surface (title/category/summary/tags only -
  # privacy_mode/content_type/attachments are not editable here, see
  # PLAN.md decision 7). Doubles as the target for `bridge--sync`'s
  # `pending_update` push (JSON format), and as a normal browser edit page
  # (HTML format).
  def update
    attrs = memo_update_params
    # Browser edit form (edit.html.erb) submits a plain comma-separated
    # `tags_csv` field rather than `memo[tags][]` array inputs (simpler
    # UX for manual editing); `bridge--sync`'s native push already sends
    # a proper `memo[tags][]` array (mirroring the local SQLite row) and
    # doesn't set `tags_csv`, so this only kicks in for the human path.
    if params[:tags_csv]
      attrs = attrs.merge(tags: params[:tags_csv].to_s.split(",").map(&:strip).reject(&:blank?))
    end

    respond_to do |format|
      if @memo.update(attrs)
        enqueue_embedding_refresh(@memo)
        format.html { redirect_to @memo, notice: "Memo was successfully updated." }
        format.json { head :no_content }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @memo.errors, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    Memo.transaction do
      current_user.memo_deletions.create!(memo_id: @memo.id, deleted_at: Time.current)
      @memo.destroy!
    end

    respond_to do |format|
      format.html { redirect_to memos_path, notice: "Memo was successfully deleted.", status: :see_other }
      format.json { head :no_content }
    end
  end

  private

  def prepare_transition_for(memo, direction)
    expected_mode = direction.to_s == "to_cloud" ? "local" : "cloud"
    raise ArgumentError, "direction must be to_cloud or to_local" unless %w[to_cloud to_local].include?(direction.to_s)
    raise ArgumentError, "memo is not eligible for this transition" unless memo.privacy_mode == expected_mode

    _capability, token = TransferCapability.issue!(user: current_user, memo: memo, direction: direction)
    { memo_id: memo.id, direction: direction, capability: token, expires_at: TransferCapability::TOKEN_TTL.from_now.iso8601 }
  end

  def parse_updated_since
    Time.iso8601(params[:updated_since])
  rescue ArgumentError, TypeError
    raise ActionController::BadRequest, "updated_since must be an ISO8601 timestamp"
  end

  def set_memo
    @memo = current_user.memos.find(params[:id])
  end

  def memo_params
    params.expect(
      memo: [
        :id, :title, :category, :summary, :privacy_mode, :content_type, :text_content,
        tags: [], link_urls: []
      ]
    )
  end

  # Phase 5: deliberately narrower than `memo_params` - privacy_mode,
  # content_type, text_content, and attachments are not editable via this
  # action (see PLAN.md decision 7). Can't reintroduce the
  # no_text_content_when_local/no_attachments_when_local violations by
  # construction, since neither field is ever permitted here.
  def memo_update_params
    params.expect(memo: [ :title, :category, :summary, tags: [] ])
  end

  # Cloud-mode content_type inference (Phase 6 decision 5). Reads straight
  # from the raw request params for file inputs (audio/images/documents
  # aren't attached to `@memo` yet at this point - `attach_content` runs
  # after `save`, see `#create`), and from `@memo`'s already-permitted
  # attributes for link_urls/text_content. Exactly one source present ->
  # that content_type; more than one -> mixed; none -> nil (existing
  # `validates :content_type, presence: true` then reports it as a normal
  # validation error, same as an explicitly blank submission always did).
  def inferred_content_type
    sources = []
    sources << :voice if params.dig(:memo, :audio).present?
    sources << :image if Array(params.dig(:memo, :images)).any?(&:present?)
    sources << :document if Array(params.dig(:memo, :documents)).any?(&:present?)
    sources << :link if @memo.link_urls.present?
    sources << :text if @memo.text_content.present?

    case sources.size
    when 0 then nil
    when 1 then sources.first
    else :mixed
    end
  end

  # Cloud mode: attaches the uploaded file(s) via Active Storage.
  # Local mode ("Full Privacy"): intentionally a no-op here — the recorder
  # controller does not upload raw content for local-mode memos; the file
  # is expected to stay on the device (native bridge work is Phase 4/5).
  def attach_content(memo)
    return unless memo.cloud?

    memo.audio.attach(params[:memo][:audio]) if params.dig(:memo, :audio).present?
    memo.images.attach(params[:memo][:images]) if params.dig(:memo, :images).present?
    memo.documents.attach(params[:memo][:documents]) if params.dig(:memo, :documents).present?
    memo.refresh_attachment_urls
  end

  # Cloud mode only (Phase 3, Deliverable 3; Phase 6 extends this beyond
  # voice/already-typed-text to image/document/link, and to `mixed` memos
  # combining more than one of these at once): kicks off the async
  # pipeline. Each present source gets its own extraction job
  # (TranscribeJob/AnalyzeImageJob/ExtractDocumentTextJob/FetchLinkJob);
  # each of those calls `ExtractionFanIn#finish_source!` when done, which
  # enqueues `CategorizeJob` only once every expected source has finished
  # (see `Memo#expected_extraction_sources`). A memo with only typed
  # text_content and nothing async pending skips straight to
  # `CategorizeJob`, same as before this phase. Local processing remains
  # on-device; server only generates a vector from synchronized metadata.
  def enqueue_processing(memo)
    if memo.cloud?
      CloudMemoProcessing.enqueue(memo)
    else
      GenerateMetadataEmbeddingJob.perform_later(memo.id)
    end
  end

  def enqueue_embedding_refresh(memo)
    if memo.cloud?
      GenerateEmbeddingJob.perform_later(memo.id)
    else
      GenerateMetadataEmbeddingJob.perform_later(memo.id)
    end
  end
end
