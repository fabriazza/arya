# Phase 7: Privacy-Mode Transition Architecture Mapping

> **Status: implemented.** This document captured the pre-implementation
> architecture mapping and requirements. See `plans/phase7.md`'s
> "Implementation notes / deviations" section for what was actually built
> (native transfer client, full local content manifest, read-only local
> content bridge) and how it reconciles with the gaps identified below.

## 1. Current Memo Rendering (Cloud vs Local)

### Cloud Mode (`privacy_mode: cloud`)
- **Rendered fields:**
  - Title, category, tags, summary (always)
  - Processing status badge (while not `done`)
  - `text_content` (if present)
  - Image descriptions from `metadata["images"][].description`
  - Image previews via `memo.images.each` (Active Storage URLs)
  - Document links via `memo.documents.each` (Active Storage URLs)
  - Link URLs with fetched title/description from `metadata["links"][]`
  - Audio player via `url_for(memo.audio)` if present
- **Hidden in Rails view:** raw attachment URLs are derived and populated by `Memo#refresh_attachment_urls` after attachment save

### Local Mode (`privacy_mode: local`)
- **Rendered fields:**
  - Title, category, tags, summary (only metadata)
  - Generic message: "This memo's content lives only on the device that created it."
- **Hidden in Rails view:** no raw content rendered (text_content always nil per validation)
- **NOT YET IMPLEMENTED:** local-mode content display (audio playback, image preview, document viewer, link opening)

## 2. Active Storage Behavior

- **Cloud-mode attachments:** `memo.audio`, `memo.images`, `memo.documents` (has_one_attached, has_many_attached)
- **Attachment lifecycle:**
  - Created: `#attach()` in `MemosController#attach_content` (Phase 6, only cloud)
  - URL derived: `Memo#refresh_attachment_urls` reads blob URLs post-save
  - Columns populated: `audio_url`, `image_urls[]`, `document_urls[]` (display/cache columns)
  - Purge: attachment deleted when blob is deleted or attachment is detached
- **No local-mode attachments:** Phase 4/5 never attach files server-side for local memos

## 3. Sync Payload (Phase 5 `GET /memos/sync.json`)

**Explicitly metadata-only** (`app/views/memos/sync.json.jbuilder`):
```json
[
  {
    "id": "uuid",
    "title": "...",
    "category": "...",
    "tags": ["..."],
    "summary": "...",
    "privacy_mode": "local|cloud",
    "content_type": "voice|text|link|image|document|mixed",
    "processing_status": "pending|transcribing|categorizing|generating_embedding|done|failed|extracting",
    "created_at": "ISO8601",
    "updated_at": "ISO8601"
  }
]
```

**Excluded intentionally:**
- `text_content` (raw text never cached on-device per Phase 5 decision 3)
- Attachment URLs (no raw files synced to local DB)
- `link_urls` (raw URLs never cached on-device)
- `metadata` (derived only, not synced)
- `embedding` (no vector search yet in Phase 5)

## 4. Native Bridge/Storage APIs (Phase 4/5)

### iOS: `LocalMemoStorage.swift`
- **File paths:**
  - `audioURL(memoId:)` → `Documents/AryaMemos/{memoId}/audio.m4a`
  - `imageURL(memoId:)` → `Documents/AryaMemos/{memoId}/image.jpg`
  - `documentURL(memoId:)` → `Documents/AryaMemos/{memoId}/document.pdf`
- **SQLite table** (`local_memos`, GRDB):
  - Metadata columns: id, title, category, summary, tags, privacyMode, contentType, processingStatus, createdAt, updatedAt, syncState
  - **Path columns (currently NOT populated):** textFilePath, audioFilePath, imageFilePaths (JSON array), documentFilePaths (JSON array), linkUrls (JSON array)
  - Generic storage: `metadata` (JSON)
  - Other: `embedding` (blob, unused Phase 5), sync bookkeeping columns

### Android: `LocalMemoStorage.kt` + `LocalMemoDatabase.kt` (Room)
- **File paths:**
  - `audioFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/audio.wav`
  - `imageFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/image.jpg`
  - `documentFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/document.pdf`
- **Room table** (`LocalMemoRecord`):
  - Metadata columns: same as iOS
  - **Path columns (currently NOT populated):** textFilePath, audioFilePath, imageFilePaths, documentFilePaths, linkUrls
  - Generic storage: `metadata` (JSON string)
  - Other: `embedding` (blob, unused Phase 5), sync bookkeeping

### Current Bridge Components (Phase 4/5)
1. **`RecorderComponent`** (voice): writes to `audioURL(memoId)`, replies only with `{transcript}` text
2. **`ImagePickerComponent`** (image): writes to `imageURL(memoId)`, replies with `{text, description}`
3. **`DocumentPickerComponent`** (document): writes to `documentURL(memoId)`, replies with `{text}`
4. **`LocalLinkFetcherComponent`** (link): fetches URL, replies with `{title, description}` (no file write)
5. **`LocalCategorizerComponent`** (categorization): accepts `{text, imageDescription}`, replies with `{title, category, tags, summary}`
6. **`SyncComponent`** (metadata sync): pulls/pushes via authenticated Rails endpoints

**Critical gap:** None of the capture bridges persist their outputs into the SQLite path fields. Image/document files are written to disk but only audio path awareness exists implicitly. Typed text and link URLs are never persisted at all (correct privacy-wise, but makes them unrecoverable).

## 5. Phase 7 Transfer Direction Requirements

### Local → Cloud Transfer
**What to collect from device:**
- `text_content` text file (if exists)
- `audio_url` file (if exists)
- `image_urls[]` files (if exist)
- `document_urls[]` files (if exist)
- `link_urls[]` array values (if exist)
- Image descriptions from `metadata["images"][]` (preserve)

**Transfer protocol:**
- Native multipart HTTP POST to `POST /memos/{id}/convert_to_cloud` with bearer token
- Parts: `memo[text_content]`, `memo[audio]` (binary), `memo[images][]` (binaries), `memo[documents][]` (binaries), `memo[link_urls][]` (text array)
- Rails response: capability token consumed; memo switched to `cloud`, content attached, pipeline reset & enqueued

**Cloud-side aftermath:**
- `MemosController#attach_content` attaches all files to Active Storage
- `Memo#refresh_attachment_urls` derives `audio_url`, `image_urls`, `document_urls`
- `MemosController#enqueue_processing` resets `text_content`, `embedding`, extraction metadata, and queues appropriate jobs
- Jobs (`TranscribeJob`, `AnalyzeImageJob`, etc.) override local-generated metadata with cloud results

### Cloud → Local Transfer
**What to manifest/download:**
- `text_content` text (if present) → sandbox text file
- `link_urls[]` array → stored in SQLite
- `audio.attached?` → download blob to `audioFile(context, memoId)` via expiring URL
- `images.attached?` → download each blob to collision-safe image files via expiring URLs
- `documents.attached?` → download each blob to collision-safe document files via expiring URLs
- `metadata["images"][]` descriptions (if present) → preserved in local SQLite metadata
- `metadata["links"][]` title/description (if present) → preserved in local SQLite metadata

**Transfer protocol:**
1. JS requests manifest: `GET /memos/{id}/convert_to_local_manifest` → Rails returns JSON with text/link content and expiring S3 URLs
2. Native downloads: streams each URL into staging directory, atomically promotes on full success
3. Native notifies Rails: `POST /memos/{id}/convert_to_local_finalize` with bearer token → Rails purges cloud content, sets `privacy_mode: local`, broadcasts update

**Cloud-side aftermath:**
- Active Storage audio/images/documents deleted
- `text_content`, `link_urls`, `audio_url`, `image_urls`, `document_urls` cleared
- `embedding`, extraction-related `metadata` fields cleared
- `privacy_mode` set to `local`
- Processing status reset to `pending` (content is now local-only)

## 6. Local Content Display (Not Yet Implemented)

### New Read-Only Bridge: `bridge--local_content`
**Purpose:** Allow web view to request platform-native display of sandboxed local files without exposing paths to JavaScript or allowing arbitrary file access.

**Protocol:**
- `web -> native "preview" { memoId, contentType, attachmentIndex }` → native opens system viewer
- `web -> native "readText" { memoId }` → native returns `{ text }`
- `web -> native "readLinks" { memoId }` → native returns `{ links: ["url1", "url2"] }`
- Native never replies with file paths or attachment data; only operational confirmations or limited text strings

**Native Implementation:**
- iOS: `AVAudioPlayerViewController`, `UIImageViewController`, `PDFViewController`, `WKWebView` for links
- Android: `MediaPlayer`, `ImageView`/Gallery intent, `PdfRenderer`, `Intent.ACTION_VIEW` for links

### View Changes Needed
- Local memo show page needs: text display area, audio player, image gallery, document viewer list, link list
- All backed by bridge calls only; no Rails-side content access

---

## Summary: Complete Local Content Manifest for Phase 7

To make Phase 7 work reliably, we must upgrade Phase 4/5 capture to populate all path fields:

| Content Type | File Path(s) | SQLite Field(s) | Bridge Reply | Phase 7 Role |
|---|---|---|---|---|
| Voice | `audioURL()` | `audioFilePath` | `{transcript}` | Upload/download audio file |
| Text (typed) | Text file (NEW) | `textFilePath` (NEW) | N/A | Upload text file OR store locally |
| Image | `imageURL()` × N | `imageFilePaths[]` | `{text, description}` | Upload/download image files |
| Document | `documentURL()` × N | `documentFilePaths[]` | `{text}` | Upload/download document files |
| Link | (no file) | `linkUrls[]` | `{title, description}` | Upload/download link URLs (no file) |

This ensures Phase 7 has a complete, discoverable manifest for every local memo's content.
