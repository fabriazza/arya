# Cloud-mode categorization via an LLM (spec section 5, all content types).
# Uses `ruby_llm` (OpenAI `gpt-4o-mini` by default, see
# config/initializers/ruby_llm.rb) so the provider is swappable later
# (Anthropic, etc.) without touching callers.
#
# Raises CategorizationError (see categorization_error.rb) on missing config
# or provider error — callers (CategorizeJob) rescue that and mark the memo
# `processing_status: failed` rather than letting it raise past the job runner.
class Categorizer
  RESULT_KEYS = %w[title category tags summary].freeze

  # @param text [String] combined text content to categorize (transcript,
  #   typed text, OCR/extracted text, etc.)
  # @return [Hash] with string keys "title", "category", "tags" (Array<String>), "summary"
  # @raise [CategorizationError] on missing config or provider error
  def categorize(text)
    raise CategorizationError, "text is blank" if text.blank?

    response = RubyLLM
      .chat
      .with_schema(CategorizationSchema)
      .ask(prompt_for(text))

    # RubyLLM parses schema-constrained JSON responses for us (response.content
    # is already a Hash with string keys), see RubyLLM::Chat#normalize_schema_response.
    parsed = response.content
    RESULT_KEYS.each do |key|
      raise CategorizationError, "response missing \"#{key}\": #{parsed.inspect}" unless parsed.is_a?(Hash) && parsed.key?(key)
    end

    parsed
  rescue RubyLLM::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError => e
    raise CategorizationError, "LLM request error: #{e.message}"
  end

  private

  def prompt_for(text)
    <<~PROMPT
      Analyze the following note and generate a title, category, tags, and
      a one-sentence summary for it.

      Note content:
      #{text}
    PROMPT
  end
end
