# Idempotently queues missing server vectors using each memo's privacy-mode
# input policy. Batches avoid loading an entire account/database at once.
class BackfillMemoEmbeddingsJob < ApplicationJob
  queue_as :default

  def perform
    Memo.where(embedding: nil).find_each do |memo|
      if memo.cloud?
        GenerateEmbeddingJob.perform_later(memo.id) if MemoEmbeddingInput.for(memo).present?
      else
        GenerateMetadataEmbeddingJob.perform_later(memo.id) if MemoEmbeddingInput.for(memo).present?
      end
    end
  end
end
