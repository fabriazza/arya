class CategorizeJob < ApplicationJob
  queue_as :default

  # Cloud-mode categorization (spec section 5, all content types), Phase 3
  # Deliverable 3: categorizing -> (hands off to GenerateEmbeddingJob)
  #
  # Runs directly after create for content types whose text is available
  # immediately (text/link/image/document once Phase 6 fills in
  # text_content), or after TranscribeJob for voice memos. Cloud mode only.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud?
    return if memo.text_content.blank?

    memo.update!(processing_status: :categorizing)
    memo.broadcast_replace_to(memo)

    result = Categorizer.new.categorize(memo.text_content)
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
end
