# RubyLLM (https://github.com/crmne/ruby_llm) — unified chat/embeddings client.
#
# Used by Phase 3 cloud-mode jobs (see PLAN.md):
#   - Services::Categorizer  -> RubyLLM.chat   (OpenAI gpt-4o-mini)
#   - Services::Embedder     -> RubyLLM.embed  (OpenAI text-embedding-3-small)
#
# NOT used for cloud transcription: Groq's Whisper endpoint is a raw audio
# upload REST call, not covered by ruby_llm's chat/embeddings abstraction, so
# TranscribeJob calls Services::GroqTranscriptionClient (Faraday) directly.
#
# API key is intentionally optional here (no account/key configured yet). If
# unset, RubyLLM calls raise at request time; jobs rescue that and mark the
# memo `processing_status: failed` with the error in `metadata["error"]`
# instead of crashing the request or the job runner.
RubyLLM.configure do |config|
  config.openai_api_key = ENV["OPENAI_API_KEY"]

  # RubyLLM 2.0 defaults OpenAI to the Responses API; keep the Chat
  # Completions endpoint this app was built and tested against.
  config.openai_protocol = :chat_completions

  config.default_model = "gpt-4o-mini"
  config.default_embedding_model = "text-embedding-3-small"
end
