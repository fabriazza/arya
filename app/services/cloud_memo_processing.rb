# Shared cloud extraction dispatcher. Both normal cloud creation and an explicit
# local-to-cloud transfer use this path so their job fan-in behavior stays equal.
class CloudMemoProcessing
  def self.enqueue(memo)
    return unless memo.cloud?

    expected = memo.expected_extraction_sources
    if expected.empty?
      CategorizeJob.perform_later(memo.id) if memo.text_content.present?
      return
    end

    TranscribeJob.perform_later(memo.id) if expected.include?("voice")
    AnalyzeImageJob.perform_later(memo.id) if expected.include?("image")
    ExtractDocumentTextJob.perform_later(memo.id) if expected.include?("document")
    FetchLinkJob.perform_later(memo.id) if expected.include?("link")
  end
end
