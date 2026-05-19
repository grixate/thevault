# Design and UX Alpha QA

Use this checklist after UI changes and before an alpha build is treated as ready.

## Core Writing Flow

- Launch with no local models or provider keys configured.
- Verify no setup wizard blocks the first note.
- Create a note with `Cmd-N`, type immediately, switch notes, return, quit, and reopen.
- Confirm the editor remains visually dominant and is not framed as a card.
- Toggle focus mode with `Cmd-Option-F`; verify sidebar, note list, tray, and extra toolbar items hide.

## Layout

- Test wide windows around 1400-1800 px: sidebar, note list, editor, and docked tray should fit without crushing text.
- Test medium windows around 1000-1200 px: intelligence tray should overlay instead of shrinking the editor.
- Test narrow/minimum usable window around 900 px: editor remains primary and no controls overlap.
- Confirm tray close, outside click, and `Esc` behavior are predictable.

## Command And Search

- Open the command palette with `Cmd-K`; it should appear as a centered overlay and focus the search field.
- Use arrow keys and Enter to open notes and actions.
- Use `Cmd-Shift-F` for search mode; keyword results should appear quickly.
- Switch search filters between All, Notes, Decisions, Questions, Tasks, Concepts, and Sources.
- Verify object search results show source-backed snippets and do not expose scores.
- Verify empty query shows common actions and recent notes.
- Verify no palette action mutates note text without explicit selection/action.

## Intelligence And Trust

- Open the intelligence tray with `Cmd-Option-I`; verify it is hidden by default on launch.
- Run object extraction on a note with a decision and confirm every object card shows a source quote.
- Use Open Source from an object card; the source note should open and the quote should highlight temporarily.
- Select text and run Create Object from Selection; verify the accepted object uses the exact selected quote.
- Ask the current note using a remote provider; verify the SwiftUI context preview appears before sending.
- Cancel the remote preview and verify no provider request is sent.

## Settings

- Verify settings sections exist: General, Appearance, Editor, Search, Local Intelligence, Providers, Privacy, Advanced.
- Confirm Advanced contains technical details and model/runtime complexity is not shown in the main UI.
- Configure and clear a provider key; verify it is stored through Keychain-backed controls.
- Enable a remote provider, set its model and base URL, save, then test connection.
- Configure the CLI provider command, arguments, and timeout.
- Refresh and clear provider run history from Privacy settings.

## Accessibility And Themes

- Review light mode and dark mode for sidebar, note list, editor, tray, command palette, settings, and object cards.
- Enable reduced motion; tray and palette transitions should become minimal.
- Enable reduced transparency; elevated panels should remain readable.
- Increase system text size; rows, settings, and object cards should not clip essential text.
- Use VoiceOver or Accessibility Inspector to confirm icon buttons have labels.
