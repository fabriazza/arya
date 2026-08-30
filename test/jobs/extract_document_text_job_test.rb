require "test_helper"

class ExtractDocumentTextJobTest < ActiveJob::TestCase
  setup do
    @memo = memos(:cloud_text)
    @memo.update_columns(text_content: nil)
    @memo.update!(processing_status: :pending)
  end

  test "extracts text from an attached PDF and enqueues CategorizeJob" do
    @memo.documents.attach(
      io: File.open(Rails.root.join("test/fixtures/files/document_sample.pdf")),
      filename: "document_sample.pdf", content_type: "application/pdf"
    )

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      ExtractDocumentTextJob.perform_now(@memo.id)
    end

    assert_match(/Team meeting notes/, @memo.reload.text_content)
  end

  test "extracts text from an attached DOCX and enqueues CategorizeJob" do
    @memo.documents.attach(
      io: File.open(Rails.root.join("test/fixtures/files/document_sample.docx")),
      filename: "document_sample.docx",
      content_type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    )

    assert_enqueued_with(job: CategorizeJob, args: [ @memo.id ]) do
      ExtractDocumentTextJob.perform_now(@memo.id)
    end

    assert_match(/Recipe notes/, @memo.reload.text_content)
  end

  test "marks the memo failed for an unsupported document content type" do
    @memo.documents.attach(
      io: StringIO.new("just plain text, not a real document format"),
      filename: "document_sample.txt", content_type: "text/plain"
    )

    assert_no_enqueued_jobs { ExtractDocumentTextJob.perform_now(@memo.id) }

    @memo.reload
    assert @memo.failed?
  end

  test "is a no-op when there are no attached documents" do
    assert_no_enqueued_jobs { ExtractDocumentTextJob.perform_now(@memo.id) }
  end
end
