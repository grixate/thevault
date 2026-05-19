# Alpha Release Checklist

## Build And Smoke

- Run `swift build`.
- Run `swift run TheVaultTestHarness`.
- Run `swift run TheVaultTestHarness --performance`.
- Launch `swift run TheVaultApp` and verify the first window opens without requiring local AI.
- Kill or omit `VaultAIEngine`; verify notes, editor, and keyword search still work.

## Fixture Vaults

- Generate deterministic QA vaults:

```bash
swift run TheVaultTestHarness --generate-fixtures /tmp/TheVaultFixtures
```

- Open the tiny, normal, dirty, and large fixture databases during manual QA.
- Verify dirty fixtures do not leak API-key-like strings through diagnostics or provider run previews.

## Privacy

- Confirm default privacy mode is `Ask Before Sending`.
- In Local Only mode, remote providers must be blocked.
- In Ask Before Sending mode, remote note-context calls must show provider, model, operation, estimated tokens, sensitivity, source titles, object titles, and context preview.
- Canceling the preview must record a cancelled run without sending the request.
- Provider run history must not store raw note bodies or source quotes.

## Local Intelligence

- Model packs should show as on-demand downloads, not required first-launch setup.
- Missing llama.cpp should show degraded local intelligence status without blocking editor, search, import, export, or settings.
- `/health`, `/status`, `/models`, `/embed`, `/generate`, `/generate-structured`, and `/jobs/cancel` should respond or fail gracefully.

## Packaging

- App data lives under Application Support, caches, logs, diagnostics, and model cache paths exposed by `VaultAppDataLocations`.
- Diagnostics export is redacted by default.
- No API keys are stored in SQLite; provider secrets stay in Keychain.
- Bundled helper resources include grammar, schema, prompt, and model registry files.

## Performance Budgets

- New note: target <= 100 ms.
- Note switch: target <= 150 ms for normal notes.
- Keyword first result: target <= 200 ms.
- Command palette open: target <= 100 ms perceived.
- Tray open: target <= 200 ms.
- No AI, network, embeddings, object validation, or database parse work runs synchronously on the typing path.
