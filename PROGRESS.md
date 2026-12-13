# MacOSTranslator — Progress

Source of truth for the product: [SPEC.md](SPEC.md). This file tracks which
milestone is active, its status, known issues, and what the owner should
check next. One milestone at a time; a milestone is done only after the
owner has accepted it.

## Milestone plan

| Milestone | Description | Status |
| --- | --- | --- |
| M1 | Skeleton: Xcode project (SwiftUI, macOS 15), menu bar app, empty two-pane window, test target, CI build+test | **Done — pending owner acceptance** |
| M2 | Manual translation: panes, language dropdowns, TranslationSession, auto-detect, translate button | **Done — pending owner acceptance** |
| M3 | Preferences: target language, source mode, launch at login | Not started |
| M4 | Global shortcut: double-press detection, accessibility permission flow | Not started |
| M5 | Text capture from clipboard on trigger | Not started |
| M6 | Polish: copy button, auto-select, swap, window position, error states | Not started |
| M7 | Should-haves: always-on-top, history, recordable shortcut | Not started |

## Current milestone: M2 — Manual translation

- Status: done, pending owner acceptance.
- What was built: the translator window now has a source-language dropdown
  (with "Detect language" on top) and a target-language dropdown (both list
  the ~20 languages Apple's on-device translation supports, target defaults
  to German), an editable source box, a read-only translation box, a
  "Detected: …" note under the source box, and a Translate button.
  Translation runs on Apple's on-device Translation framework
  (`TranslationSession`); the source language is auto-detected when
  "Detect language" is selected. The app also translates automatically about
  half a second after you stop typing. Translation happens behind a small
  protocol so the unit tests can use a mock instead of the real engine.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass
  locally — 12 tests green, covering the language list, the mock translation
  service, and the auto-translate debounce timing.
- Known issues:
  - Availability is gated at the deployment target (macOS 15.0): the
    `TranslationSession` class and its translate API are annotated
    macOS 15+ in the Xcode 27 SDK and are used without an engine-level
    gate. The single SDK member marked macOS 26+ that this app calls is the
    `installedSource:target:` session initializer, and only that call carries
    a macOS 26 availability check; if it ever runs on an older system the app
    shows a clear "not available on this version of macOS" message instead
    of failing silently. Deployment target remains macOS 15.0 per SPEC.md.
  - The first translation in a new language pair may ask to download Apple's
    on-device language model (~50–100 MB per language); that download sheet
    is handled by the system (error-state polish for this is M6).
  - Fixed edge case (owner acceptance test): when the source language (detected
    or manually selected) equals the target language, the app no longer shows
    a generic error — it automatically switches the target dropdown to a
    different language and translates into it. Fallback order: the preferred
    target (German by default) if it differs from the source, else English if
    it differs, else the first supported language that differs. So German
    text with target German → English; English text with target English →
    German. Works for the Translate button, manual language selection,
    auto-detect, and the debounced auto-translate.
  - Not in M2 (later milestones): swap button, copy button, auto-select of
    the result, character count, preferences, the global shortcut. A
    configurable fallback language belongs to M3.
  - The app is ad-hoc signed; on first launch macOS Gatekeeper may require
    right-click → Open → Open once per new build.
- Owner should check next:
  1. Download the `m2` release, unzip, right-click the app → Open → Open.
  2. Menu bar icon → Open Translator; type "Hello world" in the left box.
  3. Within ~1 second (after the German model is downloaded) the right box
     shows the German translation, and the footer shows "Detected: English".
  4. Click Translate to translate immediately; change the target dropdown to
     e.g. French and translate again.
  5. Re-test the fixed edge case: type German text (e.g. "Hallo Welt") with
     the target dropdown set to German → the target should switch to English
     by itself and the English translation should appear (no error).
  6. Then type English text (e.g. "Hello world") while the target is still
     English → the target should switch to German and the German translation
     should appear (no error).
  5. On GitHub, open the Actions tab and confirm the build+test workflow
     ran green on the push.
