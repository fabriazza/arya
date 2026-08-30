module ExtractionFanIn
  extend ActiveSupport::Concern

  private

  # Shared completion guard for the Phase 6 cloud-mode extraction jobs
  # (TranscribeJob, AnalyzeImageJob, ExtractDocumentTextJob, FetchLinkJob).
  #
  # A single memo can have more than one of (voice, image, document, link)
  # present at once (spec section 5.F "mixed"), each processed by its own
  # independent async job. `CategorizeJob` must fire exactly once, only
  # after *every* source `Memo#expected_extraction_sources` says should
  # exist for this memo has finished - not once per job. Each job calls
  # this after appending its own contribution; the last one to finish is
  # the one that actually enqueues `CategorizeJob`. Row-locked so two jobs
  # finishing at nearly the same time (e.g. an image and a document on the
  # same mixed memo) can't both read a stale `extraction_done` and neither
  # (or both) trigger it.
  def finish_source!(memo, source)
    memo.with_lock do
      done = (memo.metadata["extraction_done"] || []) | [ source ]
      memo.update_column(:metadata, memo.metadata.merge("extraction_done" => done))
    end

    memo.reload
    expected = memo.expected_extraction_sources
    return if expected.blank?

    done = memo.metadata["extraction_done"] || []
    CategorizeJob.perform_later(memo.id) if (expected - done).empty?
  end
end
