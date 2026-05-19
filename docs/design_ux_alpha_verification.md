# Design and UX Alpha Verification

This pass closes the implementation gaps from the design/UX alpha plan.

## Completed Implementation Checks

- Central design tokens and reusable UI primitives exist in `VaultDesign.swift`.
- Command palette is an overlay, not a sheet, with grouped results and keyboard selection.
- Search mode exposes filters for All, Notes, Decisions, Questions, Tasks, Concepts, and Sources.
- Object search returns source-backed object results without exposing embedding scores.
- Sidebar and note list have quieter source-list structure, context menus, delete command handling, and arrow navigation.
- Intelligence tray is hidden by default, docks on wide windows, overlays on medium/narrow windows, and keeps object source quotes visible.
- Create Object from Selection creates an accepted local object from the exact selected source quote.
- Settings include General, Appearance, Editor, Search, Local Intelligence, Providers, Privacy, and Advanced.
- Provider configuration persists enabled state, default model, base URL, and CLI command settings.
- Remote note-context calls use a SwiftUI review surface before sending.
- Provider run history can be viewed and cleared from Privacy settings.
- Toasts use a dismissible queue and avoid covering active editor text.
- SwiftUI previews cover core reusable components in light, dark, and narrow layouts.

## Automated Verification

Run:

```sh
swift build
swift run TheVaultTestHarness
swift run TheVaultTestHarness --performance
```

Expected result:

- Build succeeds.
- Harness prints `TheVaultTestHarness: all checks passed`.
- Performance smoke stays within the budgets printed by the harness.

## Native Window QA

The checklist in `docs/design_ux_qa.md` remains the native-window acceptance pass. It verifies resizing, actual light/dark rendering, VoiceOver labels, reduced motion, reduced transparency, and provider confirmation behavior in the live macOS app.
