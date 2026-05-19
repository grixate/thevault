# Native Editor Spike

Date: 2026-05-19

## Decision

The alpha editor ships with `NSTextView` on the production TextKit 1 path. The module exposes `EditorTextViewFactory` and `EditorTextKitMode.textKit2Experimental` so a future spike can swap construction behind the same SwiftUI/AppKit bridge, but the default remains TextKit 1.

## Findings

- TextKit 1 gives the most predictable large-note scrolling, selection, undo/redo, find bar, paste, and spellcheck behavior with the current AppKit bridge.
- The alpha editor needs Markdown styling overlays, source highlights, attachment placeholders, and command routing more urgently than it needs TextKit 2-only layout features.
- The implementation avoids storing rich text and keeps Markdown-ish plain text canonical, so moving to TextKit 2 later should not require a persistence migration.
- TextKit 2 remains experimental until the app can be tested against large mixed-script notes, inline attachment rendering, and object marker gutters without accessing TextKit 1-only APIs.

## Production Constraints

- AppKit owns the live text buffer.
- SwiftUI receives debounced editor state and draft text updates.
- Autosave, block parsing, embeddings, object extraction, and provider calls stay outside the typing path.
- Source spans use UTF-16 ranges because `NSTextView` and `NSRange` are UTF-16 based.
