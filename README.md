# Arya

**Second digital brain** — capture voice memos, text, links, images, and documents; auto-transcribe, tag, and categorize. Two privacy modes: **Cloud** (server-side processing) and **Full Privacy** (on-device only, metadata-only sync).

MIT Licensed.

## Idea

Arya is a personal knowledge capture tool that lets you collect thoughts, voice notes, web links, photos, and documents — then automatically organizes them with AI-powered transcription, categorization, and semantic search.

The defining feature is **dual privacy modes**:
- **Cloud mode**: Content uploaded to server, processed by cloud AI (Groq Whisper, OpenAI GPT/embeddings), fully searchable
- **Full Privacy mode**: Everything stays on your device. On-device Whisper (STT), SmolLM2 (categorization), Vision/ML Kit (OCR/classification), E5 embeddings + sqlite-vec (search). Only metadata (title, category, tags) syncs to server.

## Scope

| Capability | Cloud Mode | Full Privacy Mode |
|------------|-----------|-------------------|
| Voice capture & transcription | Groq `whisper-large-v3-turbo` | On-device WhisperKit (iOS) / whisper.cpp (Android) |
| Text, links, images, documents | Server-side extraction | On-device extraction (Vision, ML Kit, PDFKit, pdfbox) |
| Categorization & summarization | OpenAI `gpt-4o-mini` | On-device SmolLM2 via LLM.swift / llama.cpp |
| Embeddings & semantic search | OpenAI `text-embedding-3-small` + pgvector | On-device `multilingual-e5-small` + sqlite-vec |
| Content storage | Active Storage (server) | Local filesystem only (never uploaded) |
| Sync | Full content + metadata | Metadata only (title, category, tags) |
| Privacy transitions | Bidirectional Local ↔ Cloud transfer with capability tokens | Same |

**Multimodal capture**: Voice, typed text, images (OCR + classification), documents (PDF/DOCX text extraction), links (title/description fetch). Content type is inferred automatically from what you provide.

**Semantic search**: Single search box queries both cloud and local indexes, merges results with reciprocal rank fusion, deduplicates by UUID. Voice queries supported (ephemeral transcription).

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        Rails 8 Application                       │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐              │
│  │  Memo Model │  │  Controllers│  │  Services   │              │
│  │ (Cloud/Local)│  │  (CRUD,     │  │ (Groq,      │              │
│  │  validation) │  │   Sync,     │  │  OpenAI,    │              │
│  └─────────────┘  │   Search)   │  │  Embedder)  │              │
│        │          └─────────────┘  └─────────────┘              │
│        │                 │                   │                   │
│        ▼                 ▼                   ▼                   │
│  ┌─────────────────────────────────────────────────────────┐    │
│  │              Solid Queue (Background Jobs)               │    │
│  │  Transcribe → Categorize → GenerateEmbedding (fan-in)    │    │
│  │  + AnalyzeImage, ExtractDocument, FetchLink (parallel)   │    │
│  └─────────────────────────────────────────────────────────┘    │
│        │                                                       │
│        ▼                                                       │
│  ┌─────────────┐  ┌─────────────┐                              │
│  │ PostgreSQL  │  │   pgvector  │  (HNSW index for cosine NN)  │
│  │  (Primary)  │  │  (Vectors)  │                              │
│  └─────────────┘  └─────────────┘                              │
└─────────────────────────────────────────────────────────────────┘
                              │
              ┌───────────────┴───────────────┐
              ▼                               ▼
    ┌─────────────────────┐         ┌─────────────────────┐
    │   iOS App (Swift)   │         │  Android App (Kotlin)│
    │   Hotwire Native    │         │   Hotwire Native     │
    │                     │         │                     │
    │ Bridge Components:  │         │ Bridge Components:  │
    │ • Recorder          │         │ • Recorder          │
    │ • LocalCategorizer  │         │ • LocalCategorizer  │
    │ • ImagePicker       │         │ • ImagePicker       │
    │ • DocumentPicker    │         │ • DocumentPicker    │
    │ • LocalLinkFetcher  │         │ • LocalLinkFetcher  │
    │ • Sync (GRDB)       │         │ • Sync (Room)       │
    │ • PrivacyTransition │         │ • PrivacyTransition │
    │ • SemanticSearch    │         │ • SemanticSearch    │
    │                     │         │                     │
    │ On-Device Models:   │         │ On-Device Models:   │
    │ WhisperKit,         │         │ whisper.cpp,        │
    │ LLM.swift,          │         │ llama.cpp,          │
    │ Vision, PDFKit,     │         │ ML Kit, pdfbox,     │
    │ E5 + sqlite-vec     │         │ E5 + sqlite-vec     │
    └─────────────────────┘         └─────────────────────┘
```

**Key architectural decisions**:
- Single Rails codebase serves web + both native apps via Hotwire Native
- Native bridges only for on-device AI (Full Privacy mode); Cloud mode uses plain browser
- Metadata sync via authenticated WebView session — no separate native auth
- Privacy transitions use short-lived capability tokens, multipart upload, atomic promote/finalize
- Content manifest on device enables offline capture + later cloud upload

## Tech Stack

**Backend**:
- Ruby on Rails 8
- PostgreSQL + pgvector (HNSW)
- Solid Queue (background jobs, separate queue DB)
- Devise (authentication)
- Active Storage (file uploads)
- Turbo Streams (live updates)
- `ruby_llm` (OpenAI client)
- `pdf-reader`, `docx` (document extraction)
- Nokogiri (link fetching)

**Frontend**:
- Hotwire (Turbo + Stimulus)
- Tailwind CSS (via `tailwindcss-rails`)
- Importmap (no Node/build step)

**iOS**:
- Swift, XcodeGen for project generation
- GRDB (SQLite)
- WhisperKit (STT)
- LLM.swift (llama.cpp wrapper for SmolLM2)
- Vision Framework (OCR, classification)
- PDFKit (document extraction)
- sqlite-vec + `multilingual-e5-small` (local search)

**Android**:
- Kotlin, Gradle (multi-module: `:app`, `:whisper`, `:aichat`, `:semanticsearch`)
- Room (SQLite)
- whisper.cpp JNI (STT)
- llama.cpp JNI (SmolLM2)
- ML Kit (OCR, image labeling)
- pdfbox-android (document extraction)
- sqlite-vec + `multilingual-e5-small` (local search)

## Requirements

- Ruby (pinned via `mise.toml` / `.ruby-version`)
- PostgreSQL with `pgvector` extension
- **iOS**: Xcode 15+, XcodeGen (`brew install xcodegen`)
- **Android**: Android Studio / SDK, NDK 27.2.12479018, CMake 3.31.6, JDK 17

## Setup

```bash
# Clone and enter
git clone <repo-url>
cd arya

# Backend setup
bin/setup                     # bundle install + db:prepare (app + queue DBs)
cp .env.example .env           # fill in API keys (optional for local-only)

# iOS setup
cd ios
xcodegen generate
open Arya.xcodeproj
# Edit AryaServerURL in ios/project.yml to point at your Rails server

# Android setup
cd android
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
./gradlew assembleDebug
# Edit AryaServerUrl in app/build.gradle.kts or pass via -PAryaServerUrl=...
```

### Environment Variables (`.env`)

| Variable | Required | Description |
|----------|----------|-------------|
| `GROQ_API_KEY` | Cloud mode | Groq API key for Whisper transcription |
| `OPENAI_API_KEY` | Cloud mode | OpenAI API key for categorization + embeddings |
| `ADMIN_EMAIL` | Optional | Email to promote to admin for `/jobs` access |

Without API keys, cloud-mode jobs fail gracefully (memo marked `processing_status: failed`).

## Running

```bash
# Development (web + Tailwind + Solid Queue worker)
bin/dev

# Or separately:
bin/rails server        # Puma on localhost:3000
bin/rails tailwindcss:watch
bin/jobs                # Solid Queue worker
```

**Job monitoring**: Mission Control at `/jobs` (admin only, Devise auth).

**Admin promotion** (one-off, trusted shell):
```bash
# Development
ADMIN_EMAIL=you@example.com bin/rails runner 'User.find_by!(email: ENV["ADMIN_EMAIL"]).update!(admin: true)'

# Production (inside container)
RAILS_ENV=production ADMIN_EMAIL=you@example.com bin/rails runner 'User.find_by!(email: ENV["ADMIN_EMAIL"]).update!(admin: true)'
```

## Testing

```bash
# Rails tests (external APIs stubbed with webmock)
bin/rails test

# iOS tests (requires simulator)
cd ios
xcodebuild test -project Arya.xcodeproj -scheme Arya \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -skipMacroValidation -skipPackagePluginValidation

# Android tests (requires emulator/device)
cd android
./gradlew :app:connectedDebugAndroidTest
# Unit tests (no emulator):
./gradlew :app:testDebugUnitTest
```

## Project Structure

```
arya/
├── app/
│   ├── controllers/          # Memos, Sync, Search, PrivacyTransitions
│   ├── models/               # Memo, User, TransferCapability
│   ├── services/             # GroqTranscriptionClient, Categorizer, Embedder, LinkFetcher
│   ├── jobs/                 # TranscribeJob, CategorizeJob, GenerateEmbeddingJob, AnalyzeImageJob, ExtractDocumentTextJob, FetchLinkJob
│   ├── javascript/controllers/  # Stimulus controllers (incl. bridge/* for native)
│   └── views/
├── config/                   # Routes, database, queue, solid_queue
├── db/                       # Migrations, schema
├── ios/                      # iOS Hotwire Native app (XcodeGen project.yml)
│   └── Arya/Sources/
│       ├── Bridge/           # Native bridge components
│       └── OnDevice/         # Model wrappers (WhisperKit, LLM, Vision, E5)
├── android/                  # Android Hotwire Native app (multi-module Gradle)
│   ├── app/                  # Main app + bridge components
│   ├── whisper/              # whisper.cpp JNI module
│   ├── aichat/               # llama.cpp JNI module
│   └── semanticsearch/       # E5 + sqlite-vec module
└── test/                     # Rails tests + fixtures
```

## License

MIT License — see [LICENSE](LICENSE) for details.