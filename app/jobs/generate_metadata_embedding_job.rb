# Generates server-side vectors for Full Privacy memos from synchronized
# metadata only. Raw local content is unavailable by design.
class GenerateMetadataEmbeddingJob < ApplicationJob
  queue_as :default

  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.local?

    text = MemoEmbeddingInput.for(memo)
    return memo.update_column(:embedding, nil) if text.blank?

    memo.update_column(:embedding, Embedder.new.embed(text))
    memo.broadcast_replace_to(memo)
  rescue EmbeddingError => e
    Rails.logger.warn("Local metadata embedding failed for memo #{memo_id}: #{e.message}")
  end
end
