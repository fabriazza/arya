require "ruby_llm/schema"

# Structured output schema for cloud-mode image analysis (spec section
# 5.D, Phase 6 decisions 2 + 7): a single vision-capable RubyLLM call
# returns two *deliberately separate* signals rather than one blended
# string:
#   - `ocr_text`     literal text visible in the image, feeds
#                    `memo.text_content` like every other content type.
#   - `description`  what the image depicts (subject/scene), kept OUT of
#                    `text_content` and stored in `memo.metadata["images"]`
#                    instead - used for categorization and (via
#                    GenerateEmbeddingJob) the search embedding, without
#                    being conflated with literal extracted text. See
#                    PLAN.md Phase 6 decision 7 for the full rationale
#                    (a photo of a cat has no OCR text at all, but should
#                    still be categorized/searchable by what it shows).
class ImageAnalysisSchema < RubyLLM::Schema
  string :ocr_text, description: "Any legible text visible in the image, verbatim. Empty string if none."
  string :description, description: "One-sentence description of what the image depicts (subject, scene, objects) - not a transcription of any text in it."
end
