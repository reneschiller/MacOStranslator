# MacOSTranslator — Progress

Source of truth for the product: [SPEC.md](SPEC.md). This file tracks which
milestone is active, its status, known issues, and what the owner should
check next. One milestone at a time; a milestone is done only after the
owner has accepted it.

## Milestone plan

| Milestone | Description | Status |
| --- | --- | --- |
| M1 | Skeleton: Xcode project (SwiftUI, macOS 15), menu bar app, empty two-pane window, test target, CI build+test | **Done — pending owner acceptance** |
| M2 | Manual translation: panes, language dropdowns, TranslationSession, auto-detect, translate button | Not started |
| M3 | Preferences: target language, source mode, launch at login | Not started |
| M4 | Global shortcut: double-press detection, accessibility permission flow | Not started |
| M5 | Text capture from clipboard on trigger | Not started |
| M6 | Polish: copy button, auto-select, swap, window position, error states | Not started |
| M7 | Should-haves: always-on-top, history, recordable shortcut | Not started |

## Current milestone: M1 — Skeleton

- Status: done, pending owner acceptance.
- What was built: Xcode project `MacOSTranslator` (SwiftUI, macOS 15
  deployment target), menu bar app (`LSUIElement`, no Dock icon) whose menu
  offers "Open Translator" and "Quit", opening an empty two-pane translator
  window; a unit test target with 2 passing tests; a GitHub Actions workflow
  that builds and tests on every push.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both
  pass locally; the built app launches and stays menu-bar-only.
- Fixed after owner feedback: clicking "Open Translator" used to open the
  window behind other windows; it now activates the app and brings the
  translator window to the front (fixed in the `m1` release zip).
- Known issues:
  - The two panes are intentionally empty placeholders; there is no
    translation yet (that is M2).
  - The menu bar menu has only "Open Translator" and "Quit"; Preferences and
    Launch at Login come in M3+.
  - The app is ad-hoc signed; on first launch macOS Gatekeeper may require
    right-click → Open → Open once per new build.
- Owner should check next:
  1. Download the updated `m1` release, unzip, right-click the app → Open → Open.
  2. Confirm no Dock icon appears; an icon appears next to the clock.
  3. Open another app's window first, then click the menu bar icon →
     "Open Translator" → the two-pane window must come to the FRONT and be
     the active window (re-test of the fixed bug).
  4. On GitHub, open the Actions tab and confirm the build+test workflow
     ran green on the push.
