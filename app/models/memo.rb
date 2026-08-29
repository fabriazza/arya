class Memo < ApplicationRecord
  belongs_to :user

  # See spec section 3 ("The Two Privacy Modes"):
  # - local: "Full Privacy" — raw content stays on device, only metadata synced.
  # - cloud: content is processed and stored server-side.
  enum :privacy_mode, { local: 0, cloud: 1 }, default: :cloud

  # See spec section 5 ("Content Types and Creation Flows").
  enum :content_type, {
    voice: 0,
    text: 1,
    link: 2,
    image: 3,
    document: 4,
    mixed: 5
  }, default: :text

  # Cloud-mode async pipeline (Phase 3, Deliverable 3):
  # pending -> transcribing (voice only) -> categorizing -> generating_embedding -> done
  # A job that errors (e.g. missing API key) sets `failed` + `metadata["error"]`
  # instead of raising past the queue. Local-mode memos never leave `pending`
  # here - their processing happens on-device (Phase 4/5), not via these jobs.
  # NOTE: intentionally not named `embedding` - that would collide with the
  # `embedding` vector column's own generated `embedding?` / `embedding` methods.
  enum :processing_status, {
    pending: 0,
    transcribing: 1,
    categorizing: 2,
    generating_embedding: 3,
    done: 4,
    failed: 5
  }, default: :pending

  # Cloud-mode semantic search (spec section 6): nearest-neighbor lookups
  # over the `embedding` column via pgvector (see `neighbor` gem).
  has_neighbors :embedding

  # Cloud-mode content storage. For local-mode memos these are never
  # attached server-side — the raw content stays exclusively on the device
  # (spec section 3, Mode A step 4).
  has_one_attached :audio
  has_many_attached :images
  has_many_attached :documents

  validates :content_type, presence: true
  validates :privacy_mode, presence: true

  # Phase 4: the local-mode on-device bridge flow generates the memo's uuid
  # client-side (before any Rails request) so sandbox file paths are stable
  # from the first native write - see PLAN.md "Local content & sequencing".
  # `MemosController#create` permits a client-supplied `id`; guard against a
  # PK collision here (which would otherwise raise a DB-level uniqueness
  # error instead of a normal validation failure). Malformed uuid strings
  # don't need a separate check - ActiveRecord's uuid column type already
  # casts anything that isn't valid uuid syntax to nil, so the DB just
  # generates a fresh id for it instead of erroring.
  validate :id_not_already_taken, on: :create

  # Local-mode memos must never carry raw content server-side; only
  # metadata (title, category, tags, summary) may be synced (spec section 3).
  validate :no_attachments_when_local

  # Spec section 3, Mode A step 4 explicitly calls raw transcript/typed text
  # "sensitive content" alongside audio/image/document files - it must never
  # leave the device either. Phase 4's on-device bridge components never
  # populate `text_content` for local-mode submits, but this is enforced
  # server-side too as defense-in-depth (independent of client behavior).
  validate :no_text_content_when_local

  after_commit :refresh_attachment_urls, on: [ :create, :update ], if: :cloud?

  # Populates the display/derived `audio_url` / `image_urls` / `document_urls`
  # columns from the actual Active Storage attachments. Cloud mode only —
  # see Decisions in PLAN.md for why these columns are derived rather than
  # the source of truth.
  def refresh_attachment_urls
    return unless cloud?

    url_opts = Rails.application.config.action_mailer.default_url_options || {}
    new_audio_url = audio.attached? ? Rails.application.routes.url_helpers.rails_blob_url(audio, **url_opts) : nil
    new_image_urls = images.map { |img| Rails.application.routes.url_helpers.rails_blob_url(img, **url_opts) }
    new_document_urls = documents.map { |doc| Rails.application.routes.url_helpers.rails_blob_url(doc, **url_opts) }

    return if audio_url == new_audio_url && image_urls == new_image_urls && document_urls == new_document_urls

    update_columns(
      audio_url: new_audio_url,
      image_urls: new_image_urls,
      document_urls: new_document_urls
    )
  end

  private

  def no_attachments_when_local
    return unless local?

    if audio.attached? || images.attached? || documents.attached?
      errors.add(:base, "local (Full Privacy) memos must not store raw content on the server")
    end
  end

  def no_text_content_when_local
    return unless local?

    if text_content.present?
      errors.add(:base, "local (Full Privacy) memos must not store raw text content on the server")
    end
  end

  def id_not_already_taken
    return if id.blank?

    errors.add(:id, "has already been taken") if Memo.exists?(id: id)
  end
end
