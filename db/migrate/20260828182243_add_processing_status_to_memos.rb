class AddProcessingStatusToMemos < ActiveRecord::Migration[8.1]
  def change
    # Tracks Phase 3 cloud-mode job pipeline (Transcribe -> Categorize ->
    # GenerateEmbedding). Local-mode memos stay `pending` (no cloud jobs
    # run against them until Phase 4/5 native processing lands).
    add_column :memos, :processing_status, :integer, null: false, default: 0
    add_index :memos, :processing_status
  end
end
