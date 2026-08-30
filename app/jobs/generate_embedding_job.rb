class GenerateEmbeddingJob < ApplicationJob
  queue_as :default

  # Cloud-mode semantic search embedding (spec section 6), Phase 3
  # Deliverable 3: generating_embedding -> done. Final step of the pipeline.
  #
  # Phase 6 decision 7: the embedding input also includes any image
  # `description`s from `metadata["images"]`, so an image-only memo with
  # zero OCR text is still embedded by *meaning* (e.g. a cat photo), ready
  # for Phase 8's search UI without any reprocessing.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud?

    memo.update!(processing_status: :generating_embedding)
    memo.broadcast_replace_to(memo)

    text = [ memo.text_content, memo.summary, Array(memo.tags).join(" "), image_descriptions(memo) ]
      .reject(&:blank?)
      .join("\n")
    vector = Embedder.new.embed(text)

    memo.update!(embedding: vector, processing_status: :done)
    memo.broadcast_replace_to(memo)
  rescue EmbeddingError => e
    fail_memo!(memo, e)
  end

  private

  def image_descriptions(memo)
    Array(memo.metadata["images"]).filter_map { |entry| entry["description"] }.join(" ")
  end
end
