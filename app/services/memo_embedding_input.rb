# Builds embedding input without weakening Full Privacy boundaries.
# Cloud memos use server-held content. Local memos use synchronized metadata only.
class MemoEmbeddingInput
  def self.for(memo)
    new(memo).to_s
  end

  def initialize(memo)
    @memo = memo
  end

  def to_s
    parts = [ memo.title, memo.category, memo.summary, Array(memo.tags).join(" ") ]
    if memo.cloud?
      parts.insert(1, memo.text_content)
      parts << image_descriptions
    end
    parts.reject(&:blank?).join("\n")
  end

  private

  attr_reader :memo

  def image_descriptions
    Array(memo.metadata["images"]).filter_map { |entry| entry["description"] }.join(" ")
  end
end
