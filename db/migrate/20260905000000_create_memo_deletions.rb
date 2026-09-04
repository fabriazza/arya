class CreateMemoDeletions < ActiveRecord::Migration[8.1]
  def change
    create_table :memo_deletions do |t|
      t.references :user, null: false, foreign_key: true
      t.uuid :memo_id, null: false
      t.datetime :deleted_at, null: false

      t.timestamps
    end

    add_index :memo_deletions, [ :user_id, :memo_id ], unique: true
    add_index :memo_deletions, [ :user_id, :deleted_at ]
  end
end
