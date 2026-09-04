require "faraday/multipart"

# Cloud-mode voice transcription via Groq's Whisper API
# (https://console.groq.com/docs/model/whisper-large-v3-turbo).
#
# This is a direct REST call (Faraday), NOT via `ruby_llm` — ruby_llm has no
# Groq provider, and its transcription abstraction targets providers it
# already integrates with (OpenAI, Gemini, VertexAI). See
# config/initializers/ruby_llm.rb for the full rationale.
#
# Raises TranscriptionError (see transcription_error.rb) on missing config,
# missing attachment, or API error — callers (TranscribeJob) rescue that and
# mark the memo `processing_status: failed` rather than letting it raise past
# the job runner.
class GroqTranscriptionClient
  ENDPOINT = "https://api.groq.com/openai/v1/audio/transcriptions"
  MODEL = "whisper-large-v3-turbo"

  # @param memo [Memo] a cloud-mode memo with an attached :audio blob
  # @return [String] the transcribed text
  # @raise [TranscriptionError] on missing config, attachment, or API error
  def transcribe(memo)
    raise TranscriptionError, "memo has no attached audio" unless memo.audio.attached?

    transcribe_audio(
      io: StringIO.new(memo.audio.download),
      content_type: memo.audio.content_type,
      filename: memo.audio.filename.to_s
    )
  end

  # Transcribes ephemeral audio (for browser voice search) without creating
  # an Active Storage blob or Memo.
  def transcribe_audio(io:, content_type:, filename:)
    api_key = ENV["GROQ_API_KEY"]
    raise TranscriptionError, "GROQ_API_KEY is not set" if api_key.blank?

    response = connection.post do |req|
      req.headers["Authorization"] = "Bearer #{api_key}"
      req.body = {
        model: MODEL,
        file: Faraday::Multipart::FilePart.new(io, content_type, filename)
      }
    end

    unless response.success?
      raise TranscriptionError, "Groq transcription request failed (#{response.status}): #{response.body}"
    end

    parsed = JSON.parse(response.body)
    text = parsed["text"]
    raise TranscriptionError, "Groq response missing \"text\": #{response.body}" if text.nil?

    text
  rescue Faraday::Error => e
    raise TranscriptionError, "Groq request error: #{e.message}"
  rescue JSON::ParserError => e
    raise TranscriptionError, "Groq returned invalid JSON: #{e.message}"
  end

  private

  def connection
    Faraday.new(url: ENDPOINT) do |f|
      f.request :multipart
      f.adapter Faraday.default_adapter
    end
  end
end
