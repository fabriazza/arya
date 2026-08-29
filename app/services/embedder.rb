# Cloud-mode semantic search embedding generation (spec section 6). Uses
# `ruby_llm` (OpenAI `text-embedding-3-small`, 1536 dimensions, see
# config/initializers/ruby_llm.rb and Memo's `embedding` column/migration).
#
# Raises EmbeddingError (see embedding_error.rb) on missing config or
# provider error — callers (GenerateEmbeddingJob) rescue that and mark the
# memo `processing_status: failed` rather than letting it raise past the job
# runner.
class Embedder
  # @param text [String] combined text to embed (text_content + summary + tags)
  # @return [Array<Float>] a 1536-dimension embedding vector
  # @raise [EmbeddingError] on missing config or provider error
  def embed(text)
    raise EmbeddingError, "text is blank" if text.blank?

    result = RubyLLM.embed(text)
    vectors = result.vectors
    # A single String input always returns a single flat vector, but guard
    # against a nested Array (batch-shaped) response just in case.
    vectors = vectors.first if vectors.first.is_a?(Array)
    vectors
  rescue RubyLLM::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError => e
    raise EmbeddingError, "Embedding request error: #{e.message}"
  end
end
