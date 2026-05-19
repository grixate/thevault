# Editor Performance Smoke

Date: 2026-05-20

Command:

```sh
Scripts/editor-performance-smoke.sh
```

Environment:

- Release Swift package build
- Local Apple Silicon macOS environment
- In-memory SQLite database for persistence/search checks
- 120k-character generated mixed-script note with Markdown structures, checkbox, code block, URL, emoji, Cyrillic, and attachment placeholder

Latest Results:

| Check | Result | Budget |
| --- | ---: | ---: |
| Parse 120k-character note | 110.28 ms | 700 ms |
| UTF-16 source quote lookup, 500x | 1.79 ms | 250 ms |
| SQLite upsert + block parse, 120k-character note | 722.56 ms | 1500 ms |
| FTS keyword search, 120k-character note | 6.29 ms | 250 ms |

Outcome: passed.

Notes:

- This is a repeatable smoke check, not a replacement for Instruments.
- The app also emits editor OSLog/signpost events for live typing, autosave, style updates, and source highlights.
- Deeper Instruments work should still be done before a public release candidate, especially for actual TextKit scrolling and paste perception in the running app.
