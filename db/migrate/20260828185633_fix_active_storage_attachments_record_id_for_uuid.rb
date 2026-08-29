class FixActiveStorageAttachmentsRecordIdForUuid < ActiveRecord::Migration[8.1]
  # Phase 1/2 oversight: `Memo` (the only model using Active Storage so far)
  # has a `uuid` primary key, but the stock `active_storage:install`
  # migration always creates `record_id` as `bigint` (it only reads
  # `config.generators.orm`'s `primary_key_type`, which was never set
  # globally since only `Memo` opted into uuid PKs). Writing a uuid string
  # into a bigint column silently coerces via `to_i` (usually to 0), so
  # attachments looked "attached" on the in-memory record that just called
  # `.attach` but vanished on any fresh `Memo.find` (e.g. from a background
  # job) — exactly what Phase 3's TranscribeJob does. Caught while adding
  # job tests that reload the memo from the DB.
  def up
    # Any existing rows were written with a bogus record_id under the bug
    # above and are unrecoverable; safe to clear (dev/test only, no
    # production data yet).
    execute "DELETE FROM active_storage_attachments"
    change_column :active_storage_attachments, :record_id, :uuid, using: "NULL"
  end

  def down
    execute "DELETE FROM active_storage_attachments"
    change_column :active_storage_attachments, :record_id, :bigint, using: "NULL"
  end
end
