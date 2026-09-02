class CreateTransferCapabilities < ActiveRecord::Migration[8.1]
  def change
    create_table :transfer_capabilities do |t|
      t.references :user, null: false, foreign_key: true
      t.references :memo, null: false, type: :uuid, foreign_key: true
      t.integer :direction, null: false
      t.string :token_digest, null: false
      t.string :finalization_digest
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :finalized_at
      t.timestamps
    end

    add_index :transfer_capabilities, :token_digest, unique: true
    add_index :transfer_capabilities, :finalization_digest, unique: true
    add_index :transfer_capabilities, [ :memo_id, :direction, :expires_at ], name: "index_transfer_caps_scope_expiry"
  end
end
