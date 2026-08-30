# Cloud-mode image OCR + semantic description (spec section 5.D, Phase 6),
# decisions 2 + 7: reuses ruby_llm's vision-capable chat model, structured
# via ImageAnalysisSchema so OCR text and semantic description come back
# as two distinct fields rather than one blended string (see PLAN.md
# Phase 6 decision 7).
class ImageAnalyzer
  PROMPT = <<~PROMPT
    Analyze this image. Report any legible text visible in it verbatim in
    "ocr_text" (empty string if there is none), and separately, in
    "description", write a one-sentence description of what the image
    depicts (the subject or scene) - not a transcription of any text in
    it.
  PROMPT

  # @param image [ActiveStorage::Attachment, ActiveStorage::Blob] an attached image
  # @return [Hash] { "ocr_text" => String, "description" => String }
  # @raise [ImageAnalysisError] on missing config or provider error
  def analyze(image)
    response = RubyLLM
      .chat
      .with_schema(ImageAnalysisSchema)
      .ask(PROMPT, with: image)

    parsed = response.content
    %w[ocr_text description].each do |key|
      raise ImageAnalysisError, "response missing \"#{key}\": #{parsed.inspect}" unless parsed.is_a?(Hash) && parsed.key?(key)
    end

    parsed
  rescue RubyLLM::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError => e
    raise ImageAnalysisError, "Image analysis request error: #{e.message}"
  end
end
