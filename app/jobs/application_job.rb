class ApplicationJob < ActiveJob::Base
  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
  discard_on ActiveRecord::RecordNotFound

  private

  # Shared failure path for the Phase 3 cloud-mode pipeline
  # (TranscribeJob -> CategorizeJob -> GenerateEmbeddingJob). Marks the memo
  # `failed` instead of letting a client error (missing API key, provider
  # error, etc.) raise past the job and get silently retried/discarded by
  # Solid Queue. Broadcasts the failure so the UI reflects it live.
  def fail_memo!(memo, error)
    memo.update!(
      processing_status: :failed,
      metadata: memo.metadata.merge("error" => error.message)
    )
    memo.broadcast_replace_to(memo)
  end
end
