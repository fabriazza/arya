class CategorizeJob < ApplicationJob
  queue_as :default

  # Cloud-mode categorization (spec section 5, all content types), Phase 3
  # Deliverable 3 (Phase 6 revises the input composition, decision 7):
  # categorizing -> (hands off to GenerateEmbeddingJob)
  #
  # Runs once every extraction source for a memo has finished (see
  # ExtractionFanIn#finish_source!, called by TranscribeJob/
  # AnalyzeImageJob/ExtractDocumentTextJob/FetchLinkJob), or directly at
  # create for content whose text is already available synchronously
  # (typed text memos with no attachments). Cloud mode only.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud?

    content = composed_content(memo)
    return if content.blank?

    memo.update!(processing_status: :categorizing)
    memo.broadcast_replace_to(memo)

    result = Categorizer.new.categorize(content)
    memo.update!(
      title: result["title"],
      category: result["category"],
      tags: result["tags"],
      summary: result["summary"]
    )
    memo.broadcast_replace_to(memo)

    GenerateEmbeddingJob.perform_later(memo.id)
  rescue CategorizationError => e
    fail_memo!(memo, e)
  end

  private

  # Composed categorizer input (Phase 6 decision 7): literal `text_content`
  # plus, if present, a distinctly-labeled image-description section built
  # from `memo.metadata["images"]` - kept separate rather than merged into
  # `text_content` itself (that composition happens only here, in the
  # prompt-building step; it is never written back onto the memo). Link/
  # document extracted text is already part of `text_content`
  # (FetchLinkJob/ExtractDocumentTextJob append it there directly) so no
  # separate handling is needed for those.
  def composed_content(memo)
    sections = []
    sections << memo.text_content if memo.text_content.present?

    descriptions = Array(memo.metadata["images"]).filter_map { |entry| entry["description"] }
    sections << "Image content: #{descriptions.join(" | ")}" if descriptions.present?

    sections.join("\n\n")
  end
end
