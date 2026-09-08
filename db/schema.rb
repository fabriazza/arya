# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_09_08_170000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "vector"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.uuid "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "memo_deletions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "deleted_at", null: false
    t.uuid "memo_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "deleted_at"], name: "index_memo_deletions_on_user_id_and_deleted_at"
    t.index ["user_id", "memo_id"], name: "index_memo_deletions_on_user_id_and_memo_id", unique: true
    t.index ["user_id"], name: "index_memo_deletions_on_user_id"
  end

  create_table "memos", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "audio_url"
    t.string "category"
    t.integer "content_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.jsonb "document_urls", default: [], null: false
    t.vector "embedding", limit: 1536
    t.jsonb "image_urls", default: [], null: false
    t.jsonb "link_urls", default: [], null: false
    t.jsonb "metadata", default: {}, null: false
    t.integer "privacy_mode", default: 0, null: false
    t.integer "processing_status", default: 0, null: false
    t.text "summary"
    t.jsonb "tags", default: [], null: false
    t.text "text_content"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["category"], name: "index_memos_on_category"
    t.index ["content_type"], name: "index_memos_on_content_type"
    t.index ["embedding"], name: "index_memos_on_embedding_cosine", opclass: :vector_cosine_ops, where: "(embedding IS NOT NULL)", using: :hnsw
    t.index ["privacy_mode"], name: "index_memos_on_privacy_mode"
    t.index ["processing_status"], name: "index_memos_on_processing_status"
    t.index ["tags"], name: "index_memos_on_tags", using: :gin
    t.index ["user_id"], name: "index_memos_on_user_id"
  end

  create_table "transfer_capabilities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "direction", null: false
    t.datetime "expires_at", null: false
    t.string "finalization_digest"
    t.datetime "finalized_at"
    t.uuid "memo_id", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.bigint "user_id", null: false
    t.index ["finalization_digest"], name: "index_transfer_capabilities_on_finalization_digest", unique: true
    t.index ["memo_id", "direction", "expires_at"], name: "index_transfer_caps_scope_expiry"
    t.index ["token_digest"], name: "index_transfer_capabilities_on_token_digest", unique: true
    t.index ["user_id"], name: "index_transfer_capabilities_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "theme_preference", default: "device", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "memo_deletions", "users"
  add_foreign_key "memos", "users"
  add_foreign_key "transfer_capabilities", "memos"
  add_foreign_key "transfer_capabilities", "users"
end
