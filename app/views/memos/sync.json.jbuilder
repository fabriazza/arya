# Cursor-bounded metadata sync for both native apps. Raw memo content and
# attachment URLs remain excluded. Deletion tombstones let every device
# remove stale metadata, private files, pending changes, and search vectors.
json.cursor @sync_cursor.iso8601(6)
json.memos do
  json.array! @memos do |memo|
    json.id memo.id
    json.title memo.title
    json.category memo.category
    json.tags memo.tags
    json.summary memo.cloud? ? memo.summary : nil
    json.privacy_mode memo.privacy_mode
    json.content_type memo.content_type
    json.processing_status memo.processing_status
    json.created_at memo.created_at.iso8601(6)
    json.updated_at memo.updated_at.iso8601(6)
  end
end
json.deletions @deletions.map(&:memo_id)
