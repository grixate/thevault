# Remaining Specs Implementation Report

This report tracks the alpha implementation pass across the remaining specs received on May 20, 2026.

## Local AI Engine

- Added bundled helper resources for object extraction grammar, schema, prompts, and a model registry manifest.
- Added `/status` as a health-compatible helper endpoint and kept notes/search usable when llama.cpp is missing.
- Kept model downloads on demand in the user cache. The app stores only registry metadata and status; large GGUF files are not bundled into the repository.
- Added helper cancellation client support for `/jobs/cancel`.
- Added persistent `ai_jobs` and `compiler_runs` stores so embedding/extraction work can be tracked, cancelled, and audited without blocking typing.

## QA And Performance

- Added deterministic fixture vault generation through `swift run TheVaultTestHarness --generate-fixtures <directory>`.
- Added harness coverage for AI job lifecycle, compiler runs, object search, retrieval context packaging, diagnostics redaction, model registry decoding, and correction export redaction.
- Kept the performance smoke path in `swift run TheVaultTestHarness --performance` for large-note parsing, UTF-16 ranges, SQLite upsert, and FTS search.
- Added manual QA notes in `docs/design_ux_qa.md` and retained editor/design verification docs.

## Packaging, Model Downloads, Distribution

- Centralized local app paths in `VaultAppDataLocations`: Application Support, model cache, caches, logs, diagnostics, and database path.
- Added diagnostics bundle export that is redacted by default and avoids note bodies, prompts, source quotes, API keys, and model outputs.
- Model registry and helper resources are packaged with `VaultAIEngine`; model binaries remain on demand in cache.

## Data Model And Migrations

- Added additive v3 migration with `embedding_models`, `ai_jobs`, `provider_configs`, `note_snapshots`, `compiler_runs`, note sensitivity/version/hash fields, and space remote-policy fields.
- Added indexes for note filtering, objects, provider runs, and AI jobs.
- Added stores for AI jobs, compiler runs, object relations, retrieval context construction, diagnostics, and fixture vaults.
- Kept existing vaults migratable rather than rebuilding the database.

## Privacy And Trust

- Expanded privacy modes with explicit `Allow Remote`, while keeping `Ask Before Sending` as the safe default.
- Remote calls now receive source titles, object titles, estimated tokens, and sensitive-content metadata.
- Sensitive context always requires an explicit confirmation preview unless the provider is local/offline.
- Provider run history stores redacted context length and SHA-256 instead of raw note text.
- Diagnostics and correction exports are redacted by default.

## Provider Router

- Added model listing to the provider protocol and concrete adapters.
- Added richer provider capabilities and requirement matching for future routing policy.
- Provider settings now persist enablement, default model, and base URL configuration.
- Implemented concrete list-model behavior for local helper, OpenAI-compatible, Anthropic, CLI, and stubs.

## Search And Retrieval

- Added object search alongside note FTS results.
- Added `RetrievalContextBuilder` to construct source-aware packages for current note and search-based context.
- Context packages carry source note IDs/titles, block IDs, ranges, estimated token counts, and sensitive flags.
- Keyword results remain immediate; semantic enrichment remains behind the existing vector adapter.

## Object System And Semantic Compiler

- Added object relation model/store and local rule-based relation proposals.
- Added compiler run persistence for extraction/indexing audit trails.
- Added correction event export with redaction.
- Source quote validation remains the hard gate before objects enter trusted storage.

## Intentional Alpha Boundaries

- Full notarized `.app` distribution, Sparkle-style updates, and signed installer creation still require Apple Developer credentials outside the repository.
- Real model runtime quality depends on the installed llama.cpp build and downloaded model packs. The app handles missing runtimes gracefully.
- sqlite-vec remains isolated behind the vector adapter; SQLite BLOB fallback is the implemented alpha default.
- Global search has filters and grouped results, but richer saved-search syntax can land after alpha stabilization.
