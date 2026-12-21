# Contributing to Arya

Thanks for considering a contribution. Issues, bug reports, documentation fixes and pull requests are all welcome.

## Development setup

1. Install Ruby (see `.ruby-version`), PostgreSQL with the `pgvector` extension, and `mise` if you use it.
2. `bin/setup` (bundle install + db:prepare for app and queue DBs).
3. `cp .env.example .env` and fill in `GROQ_API_KEY` / `OPENAI_API_KEY` for Cloud mode (optional for local-only work).
4. `bin/dev` and open <http://localhost:3000>.
5. `bin/rails test`, `bin/rubocop`, `bin/brakeman`

Native apps (only needed for on-device/Full Privacy work):

- **iOS**: Xcode 15+, XcodeGen (`cd ios && xcodegen generate`).
- **Android**: Android Studio / SDK, NDK 27.2.12479018, CMake 3.31.6, JDK 17 (`cd android && ./gradlew assembleDebug`).

## Pull requests

- Keep changes focused; one feature or fix per pull request.
- Add or update tests for behavior changes (Rails tests in `test/`, iOS/Android tests where relevant).
- Run `bin/rails test`, `bin/rubocop` and `bin/brakeman` before opening the PR.
- Update README/docs when adding a new ingestion source, config option, native bridge or UI screen.
- Never commit real API keys, `.env` files or user data.

## Style

- Ruby: RuboCop Rails Omakase (`.rubocop.yml`).
- Views: ERB + Tailwind utility classes; no Node build step (Importmap).
- Swift/Kotlin: match surrounding code conventions in `ios/` and `android/`.
- Commits: short imperative subject, optional scope, e.g. `feat(bridge): add local document picker`.

## Reporting security issues

Do not open public issues for vulnerabilities; see `SECURITY.md`.
