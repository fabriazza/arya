# Capability-authenticated raw-content transfer endpoints. They intentionally
# bypass cookie authentication: the native client receives only a short-lived,
# single-use credential scoped to a memo and direction.
class PrivacyTransitionsController < ApplicationController
  skip_before_action :authenticate_user!
  skip_forgery_protection
  before_action :require_bearer_token

  def to_cloud
    capability = TransferCapability.consume(@bearer_token, direction: :to_cloud)
    return render_capability_error unless capability

    memo = capability.memo
    return render json: { error: "memo is no longer local" }, status: :conflict unless memo.local?

    memo.assign_attributes(
      privacy_mode: :cloud,
      text_content: transfer_params[:text_content].presence,
      link_urls: Array(transfer_params[:link_urls]).reject(&:blank?),
      embedding: nil,
      processing_status: :pending,
      metadata: transferred_metadata
    )
    attach_uploaded_content(memo)
    memo.content_type = inferred_content_type(memo)
    memo.save!
    memo.refresh_attachment_urls
    CloudMemoProcessing.enqueue(memo)

    render json: { memo_id: memo.id, privacy_mode: memo.privacy_mode, processing_status: memo.processing_status }
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end

  def to_local_manifest
    capability = TransferCapability.consume(@bearer_token, direction: :to_local)
    return render_capability_error unless capability

    memo = capability.memo
    return render json: { error: "memo is no longer cloud" }, status: :conflict unless memo.cloud?

    finalization_token = capability.issue_finalization!
    render json: {
      memo_id: memo.id, text_content: memo.text_content, link_urls: memo.link_urls,
      metadata: memo.metadata.slice("images", "links"),
      audio: attachment_manifest(memo.audio), images: memo.images.map { |a| attachment_manifest(a) },
      documents: memo.documents.map { |a| attachment_manifest(a) },
      finalization_capability: finalization_token
    }
  end

  def finalize_to_local
    capability = TransferCapability.find_by(finalization_digest: TransferCapability.digest(@bearer_token), direction: :to_local)
    return render_capability_error unless capability&.consume_finalization(@bearer_token)

    memo = capability.memo
    return render json: { error: "memo is no longer cloud" }, status: :conflict unless memo.cloud?

    Memo.transaction do
      memo.audio.purge if memo.audio.attached?
      memo.images.purge if memo.images.attached?
      memo.documents.purge if memo.documents.attached?
      memo.update!(
        privacy_mode: :local, text_content: nil, summary: nil, link_urls: [], audio_url: nil,
        image_urls: [], document_urls: [], embedding: nil, metadata: {},
        processing_status: :pending
      )
    end
    GenerateMetadataEmbeddingJob.perform_later(memo.id)
    render json: { memo_id: memo.id, privacy_mode: memo.privacy_mode }
  end

  private

  def require_bearer_token
    @bearer_token = request.authorization.to_s.delete_prefix("Bearer ").presence
    render_capability_error unless @bearer_token
  end

  def render_capability_error
    render json: { error: "invalid, used, or expired transfer capability" }, status: :unauthorized
  end

  def transfer_params
    params.expect(memo: [ :text_content, { link_urls: [], image_descriptions: [] } ])
  end

  def attach_uploaded_content(memo)
    memo.audio.attach(params.dig(:memo, :audio)) if params.dig(:memo, :audio).present?
    memo.images.attach(Array(params.dig(:memo, :images)).reject(&:blank?)) if params.dig(:memo, :images).present?
    memo.documents.attach(Array(params.dig(:memo, :documents)).reject(&:blank?)) if params.dig(:memo, :documents).present?
  end

  def transferred_metadata
    descriptions = Array(transfer_params[:image_descriptions]).reject(&:blank?)
    descriptions.empty? ? {} : { "images" => descriptions.map { |description| { "description" => description } } }
  end

  def inferred_content_type(memo)
    sources = []
    sources << :voice if memo.audio.attached?
    sources << :image if memo.images.attached?
    sources << :document if memo.documents.attached?
    sources << :link if memo.link_urls.present?
    sources << :text if memo.text_content.present?
    sources.one? ? sources.first : :mixed
  end

  def attachment_manifest(attachment)
    return nil unless attachment.attached?

    blob = attachment.blob
    { filename: blob.filename.to_s, content_type: blob.content_type, byte_size: blob.byte_size,
      url: blob.url(expires_in: 10.minutes, disposition: "attachment") }
  end
end
