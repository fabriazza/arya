require "pdf-reader"
require "docx"

class ExtractDocumentTextJob < ApplicationJob
  queue_as :default

  include ExtractionFanIn

  PDF_CONTENT_TYPE = "application/pdf"
  DOCX_CONTENT_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

  # Cloud-mode document text extraction (spec section 5.E), Phase 6:
  # pending -> extracting -> fan-in to CategorizeJob. Dispatches to
  # `pdf-reader` or `docx` (both pure-Ruby, no system deps) based on each
  # attachment's content type - decision 3 confirms both PDF *and* DOCX
  # this phase, wider than local mode's PDF-only native pickers (Phase 4's
  # PDFKit/pdfbox-android), an accepted asymmetry.
  def perform(memo_id)
    memo = Memo.find(memo_id)
    return unless memo.cloud? && memo.documents.attached?

    memo.update!(processing_status: :extracting)
    memo.broadcast_replace_to(memo)

    chunks = memo.documents.map { |document| extract(document) }.compact_blank
    memo.update!(text_content: [ memo.text_content, *chunks ].compact_blank.join("\n"))
    memo.broadcast_replace_to(memo)

    finish_source!(memo, "document")
  rescue DocumentExtractionError => e
    fail_memo!(memo, e)
  end

  private

  def extract(document)
    case document.content_type
    when PDF_CONTENT_TYPE
      extract_pdf(document)
    when DOCX_CONTENT_TYPE
      extract_docx(document)
    else
      raise DocumentExtractionError, "unsupported document content type: #{document.content_type}"
    end
  rescue DocumentExtractionError
    raise
  rescue StandardError => e
    raise DocumentExtractionError, "failed to extract text from #{document.filename}: #{e.message}"
  end

  def extract_pdf(document)
    reader = PDF::Reader.new(StringIO.new(document.download))
    reader.pages.map(&:text).join("\n")
  end

  def extract_docx(document)
    doc = Docx::Document.new(StringIO.new(document.download))
    doc.paragraphs.map(&:to_s).join("\n")
  end
end
