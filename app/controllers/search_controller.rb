class SearchController < ApplicationController
  MAX_QUERY_LENGTH = 500
  MAX_AUDIO_BYTES = 20.megabytes
  RESULT_LIMIT = 20

  def index
  end

  def results
    query = normalized_query
    vector = Embedder.new.embed(query)
    memos = current_user.memos
      .where.not(embedding: nil)
      .nearest_neighbors(:embedding, vector, distance: "cosine")
      .limit(RESULT_LIMIT)

    render json: { results: memos.map { |memo| result_json(memo) } }
  rescue ActionController::ParameterMissing, ActionController::BadRequest => e
    render json: { error: e.message }, status: :bad_request
  rescue EmbeddingError => e
    render json: { error: e.message }, status: :bad_gateway
  end

  def transcribe
    audio = params.require(:audio)
    unless audio.respond_to?(:tempfile) && audio.content_type.to_s.start_with?("audio/")
      return render json: { error: "audio file is required" }, status: :unprocessable_entity
    end
    if audio.size > MAX_AUDIO_BYTES
      return render json: { error: "audio file is too large" }, status: :payload_too_large
    end

    text = GroqTranscriptionClient.new.transcribe_audio(
      io: audio.tempfile,
      content_type: audio.content_type,
      filename: audio.original_filename
    )
    render json: { transcript: text }
  rescue ActionController::ParameterMissing => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue TranscriptionError => e
    render json: { error: e.message }, status: :bad_gateway
  end

  private

  def normalized_query
    query = params.require(:q).to_s.squish
    raise ActionController::BadRequest, "query must not be blank" if query.blank?
    raise ActionController::BadRequest, "query is too long" if query.length > MAX_QUERY_LENGTH

    query
  end

  def result_json(memo)
    {
      id: memo.id,
      title: memo.title.presence || "Untitled",
      category: memo.category,
      summary: memo.summary,
      tags: Array(memo.tags),
      content_type: memo.content_type,
      privacy_mode: memo.privacy_mode,
      created_at: memo.created_at.iso8601,
      url: memo_path(memo),
      distance: memo.neighbor_distance
    }
  end
end
