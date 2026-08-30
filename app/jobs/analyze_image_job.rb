class AnalyzeImageJob < ApplicationJob
  queue_as :default

  include ExtractionFanIn

  # Cloud-mode image analysis (spec section 5.D), Phase 6:
  # pending -> extracting -> fan-in to CategorizeJob (see
  # ExtractionFanIn#finish_source! - a mixed memo can have other
  # extraction jobs in flight too).
  #
  # One ImageAnalyzer (vision LLM) call per attached image. `ocr_text` is
  # appended to `memo.text_content`, same as every other content type;
  # `description` is appended to `memo.metadata["images"]` and
  # deliberately kept separate (decision 7) - never merged into
  # `text_content`, but still consumed by CategorizeJob's prompt
  # composition and GenerateEmbeddingJob's embedding input.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud? && memo.images.attached?

    memo.update!(processing_status: :extracting)
    memo.broadcast_replace_to(memo)

    analyzer = ImageAnalyzer.new
    ocr_chunks = []
    images_metadata = []

    memo.images.each do |image|
      result = analyzer.analyze(image)
      ocr_chunks << result["ocr_text"] if result["ocr_text"].present?
      if result["description"].present?
        images_metadata << { "attachment_id" => image.id, "description" => result["description"] }
      end
    end

    memo.update!(
      text_content: [ memo.text_content, *ocr_chunks ].compact_blank.join("\n"),
      metadata: memo.metadata.merge("images" => (memo.metadata["images"] || []) + images_metadata)
    )
    memo.broadcast_replace_to(memo)

    finish_source!(memo, "image")
  rescue ImageAnalysisError => e
    fail_memo!(memo, e)
  end
end
