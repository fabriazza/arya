# Security Policy

## Supported versions

Only the latest released version of Arya receives security updates.

## Reporting a vulnerability

Please report vulnerabilities privately using GitHub's "Report a vulnerability" (Security → Advisories) feature on the repository. Do not open a public issue.

Include steps to reproduce, affected version/commit, and impact. We will acknowledge the report within a few days and coordinate a fix and disclosure.

## Self-hosting notes

- Arya has two privacy modes: **Cloud** (content uploaded to server, processed by cloud AI) and **Full Privacy** (content stays on device; only metadata syncs). Verify your deployment matches user expectations before inviting others.
- Cloud mode sends content to Groq and OpenAI. Keep `GROQ_API_KEY` and `OPENAI_API_KEY` secret and rotate them if leaked; never commit `.env`.
- Privacy transitions use short-lived capability tokens and multipart upload. Treat upload URLs and tokens as sensitive.
- Auth is Devise-based. Promote admins only from a trusted shell (`ADMIN_EMAIL=... bin/rails runner ...`); `/jobs` exposes job payloads.
- Always serve Arya over HTTPS in production, set a strong `SECRET_KEY_BASE`/`RAILS_MASTER_KEY`, and keep PostgreSQL private.
- Local uploads (Active Storage / on-device files) may contain sensitive personal notes, audio, images and documents. Back up and access-control them accordingly.
- API keys in the mobile apps or `project.yml`/`build.gradle.kts` should never be production secrets.
