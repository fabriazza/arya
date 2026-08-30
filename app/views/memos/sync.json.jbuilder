# Phase 5 metadata-only pull sync payload for the on-device `bridge--sync`
# component - see PLAN.md "Rails: new sync + update surface". Deliberately
# excludes `text_content` and any attachment/*_url fields: local-mode
# memos never have them server-side anyway (see Memo's
# no_text_content_when_local/no_attachments_when_local validations), and
# cloud-mode memos' actual content is intentionally not cached on-device
# this phase (decision 3) - only metadata mirrors into the local index.
json.array! @memos do |memo|
  json.id memo.id
  json.title memo.title
  json.category memo.category
  json.tags memo.tags
  json.summary memo.summary
  json.privacy_mode memo.privacy_mode
  json.content_type memo.content_type
  json.processing_status memo.processing_status
  json.created_at memo.created_at.iso8601
  json.updated_at memo.updated_at.iso8601
end
