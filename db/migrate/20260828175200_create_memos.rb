class CreateMemos < ActiveRecord::Migration[8.1]
  def change
    create_table :memos, id: :uuid, default: "gen_random_uuid()" do |t|
      t.references :user, null: false, foreign_key: true

      t.string :title
      t.string :category
      t.jsonb :tags, null: false, default: []
      t.text :summary

      # privacy_mode: 'local' (Full Privacy, content stays on device) or 'cloud'
      # (content processed/stored server-side). See spec section 3.
      t.integer :privacy_mode, null: false, default: 0

      # content_type: voice, text, link, image, document, mixed
      t.integer :content_type, null: false, default: 0

      # For text/voice memos, and extracted text for image/document/link memos
      # (used for search and embedding generation in Phase 8).
      t.text :text_content

      # Derived/display columns populated from Active Storage attachments
      # (cloud mode only). For local-mode memos these stay nil server-side,
      # since raw content never leaves the device (spec section 3, Mode A).
      t.string :audio_url
      t.jsonb :image_urls, null: false, default: []
      t.jsonb :document_urls, null: false, default: []

      t.jsonb :link_urls, null: false, default: []
      t.jsonb :metadata, null: false, default: {}

      # NOTE: `embedding` (pgvector) column intentionally omitted here;
      # added via its own migration in Phase 8 once the embedding model(s)
      # and dimension(s) for cloud vs local are decided.

      t.timestamps
    end

    add_index :memos, :privacy_mode
    add_index :memos, :content_type
    add_index :memos, :category
    add_index :memos, :tags, using: :gin
  end
end
