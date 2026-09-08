class RemoveSyncedSummariesFromLocalMemos < ActiveRecord::Migration[8.1]
  def up
    # Full Privacy sync permits organizational metadata only. Generated
    # summaries can reproduce source text verbatim, so purge prior copies.
    execute <<~SQL
      UPDATE memos
      SET summary = NULL
      WHERE privacy_mode = 0 AND summary IS NOT NULL
    SQL
  end

  def down
    # Removed private summaries cannot be reconstructed safely.
  end
end
