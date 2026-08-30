class TranscribeJob < ApplicationJob
  queue_as :default

  include ExtractionFanIn

  # Cloud-mode voice transcription (spec section 5.A, Phase 3 Deliverable 3):
  # pending -> transcribing -> fan-in to CategorizeJob (see
  # ExtractionFanIn#finish_source! - Phase 6 extends this so a mixed memo
  # with voice *and* e.g. an image waits for both before categorizing,
  # rather than always firing CategorizeJob the moment transcription ends).
  #
  # Cloud mode only. Local-mode ("Full Privacy") voice memos are transcribed
  # on-device (Phase 4/5) and never reach this job.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud? && memo.voice?

    memo.update!(processing_status: :transcribing)
    memo.broadcast_replace_to(memo)

    text = GroqTranscriptionClient.new.transcribe(memo)
    memo.update!(text_content: text)
    memo.broadcast_replace_to(memo)

    finish_source!(memo, "voice")
  rescue TranscriptionError => e
    fail_memo!(memo, e)
  end
end
