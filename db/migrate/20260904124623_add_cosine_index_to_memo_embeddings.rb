class AddCosineIndexToMemoEmbeddings < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    execute <<~SQL
      CREATE INDEX CONCURRENTLY IF NOT EXISTS index_memos_on_embedding_cosine
      ON memos USING hnsw (embedding vector_cosine_ops)
      WHERE embedding IS NOT NULL
    SQL
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS index_memos_on_embedding_cosine"
  end
end
