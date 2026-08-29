class AddEmbeddingToMemos < ActiveRecord::Migration[8.1]
  def change
    # Cloud-mode semantic search (spec section 6). 1536 = OpenAI
    # text-embedding-3-small dimension (see PLAN.md decisions).
    add_column :memos, :embedding, :vector, limit: 1536
  end
end
