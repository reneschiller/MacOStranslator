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
| M3 | Preferences: target language, source mode, launch at login | **Done — pending owner acceptance** |
| M4 | Global shortcut: double-press detection, accessibility permission flow | **Done — pending owner acceptance** |
| M5 | Text capture from clipboard on trigger | **Done — pending owner acceptance** |
| M6 | Polish: copy button, auto-select, swap, window position, error states | **Done — pending owner acceptance** |
| M7 | Should-haves: always-on-top, history, recordable shortcut | **Done — pending owner acceptance** |
| M8 | Release versioning & update convenience: app version 1.0.0, semantic tags (v1.0.0+), CHANGELOG.md, Install-Update.command in every release zip, README.md | **Done — pending owner acceptance** |
| M9 | Automatic updates via the Sparkle framework: SPM integration, signed appcast feed, EdDSA key pair (private key never in repo), Preferences "Updates" section; released as v1.1.0 | **Done — pending owner acceptance** |
| M10 | Version display everywhere: menu bar menu and translator window title show "version (build N)"; Preferences → Updates shows current version and newest available version | **Done — pending owner acceptance** |

**Milestone phase complete:** M1–M10 are all done and accepted (M10 released as **v1.1.0, build 3** — re-release under the same tag with the next unique build number; the v1.1.0 assets were replaced and re-signed). There is no "next milestone" anymore: from now on the project works **issue-based** — all ongoing work is organized as GitHub Issues in this repo. See SPEC.md section 16 ("Issue-based workflow (after the milestone phase)") for the backlog rules, per-issue versioning, the standard implementation prompt, and owner acceptance. The next task is always the highest-priority open issue the owner chose.

## Current issue: #14 — Feature: two preferred target languages (pinned at the top of the dropdowns) + quick switch button — **IMPLEMENTED and RELEASED as v1.7.0 (build 23), batched with issue #13, pending owner acceptance**

- Status: implemented, tested, committed and pushed; CI green. Released as
  **v1.7.0 (build 23)** — the single batched MINOR release for issues #13 +
  #14 per the owner's batching decision (SPEC.md sections 13 and 16): one
  version bump (1.6.2 → 1.7.0), one unique increasing build number (22 → 23),
  one tag, one signed appcast, one CHANGELOG block listing both issues. The
  issue stays open until the owner verifies its acceptance checklist on that
  release.
- What changed (plain language): Preferences now has a **Second preferred
  target language** (default German) next to the existing preferred target
  language (default English). The two must differ — if you pick the same
  language for both, the other one automatically moves to a different
  language (same validation style as the old fallback rule). Both preferred
  languages are pinned at the **top of the language dropdowns** in the
  translator window (source and target), followed by a small divider and then
  all other languages; "Detect language" stays at the very top of the source
  dropdown. A new small **switch button** next to the target-language
  dropdown toggles the target between the two preferred languages with one
  click: current = first → second, current = second → first, current =
  neither → first. The switch re-translates the current text immediately
  (issue #11); if the new target equals the source language, the calm grey
  "nothing to translate" info appears — that IS the optimization mode, and
  the AI pane polishes the text when an API key is configured (issue #10).
  The global shortcut still translates into the FIRST preferred language, the
  window's initial target remains the first preferred language, and "Reset to
  defaults" restores English + German.
- Code: `Preferences.swift` — new persisted `secondPreferredTargetLanguage`
  (key `secondPreferredTargetLanguageCode`, default German) with must-differ
  validation in both directions (whichever language the user changes wins;
  the other moves via the re-added `languageDifferent(from:preferring:)`
  helper, preferring German; a stored equal pair is repaired on load);
  `defaultSecondPreferredTargetLanguage`; `resetToDefaults()` now restores
  both. `PreferencesView.swift` — the "Second preferred target language"
  picker + explanatory caption in the Translation section; reset help texts
  updated. `SupportedLanguage.swift` — new pure
  `dropdownLanguages(firstPreferred:secondPreferred:)` helper (pinned pair +
  remaining languages, deduplicated). `TranslatorViewModel.swift` — new
  `togglePreferredTargetLanguage()` + pure `nonisolated static
  toggledPreferredTarget(current:first:second:)` (first → second, else →
  first); assigning `targetLanguage` re-uses the issue-#11 didSet, so the
  re-translate / same-language info composition needs no extra wiring.
  `TranslatorView.swift` — both pickers now render
  `ForEach(dropdownLanguages.pinned)` + `Divider()` +
  `ForEach(dropdownLanguages.rest)` (the source picker keeps "Detect
  language" on top); new small switch button (`repeat` icon) next to the
  target dropdown calling `togglePreferredTargetLanguage()` +
  `refocusSource()` (issue-#13 control). `project.pbxproj`:
  MARKETING_VERSION 1.6.2 → 1.7.0, CURRENT_PROJECT_VERSION 22 → 23 (all four
  configurations).
- Tests: 9 new issue-#14 tests in `MacOSTranslatorTests.swift` — second
  preferred defaults/persistence/unknown-code fallback; must-differ
  validation (both directions + stored-equal-pair repair); reset restores
  English + German (persisted); dropdown ordering (pinned pair in order, rest
  excludes them and keeps order, union covers all languages, dedupe); the
  pure toggle rule (1→2, 2→1, neither→1); end-to-end switch re-translates
  immediately with the new target (mock service); switch with neither active
  jumps to the first and an empty source sends nothing; switch to
  source == target shows the issue-#10 info state with no engine call; and a
  source-level guard (Preferences model + UI, both pickers' pinned/divider/
  rest content, switch button wiring, view-model toggle). One existing guard
  updated: `testSourceFocusIsWiredSourceGuard` now expects 12
  `refocusSource()` occurrences (the new switch button is the 11th call
  site). Bundle-version test expects 1.7.0 / build 23.
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass —
  BUILD SUCCEEDED; built app's Info.plist carries 1.7.0 / 23. Full suite via
  `xcrun xctest` on the Release test bundle (`xcodebuild test` hangs in this
  sandbox, as in previous issues): **234 tests (225 previous + 9 new), only
  the known pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey`
  failure** (reads the real login Keychain; green on the clean CI runner —
  the Actions workflow is authoritative). `appcast.xml` refreshed for 1.7.0
  (build 23), EdDSA signature produced with `sign_update --ed-key-file` and
  verified with `sign_update --verify` (a bogus signature fails verification,
  the real one passes).
- Release: GitHub Release **v1.7.0** with assets `MacOSTranslator-v1.7.0.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`, with
  plain-language notes naming both issues; one `CHANGELOG.md` block for 1.7.0
  listing both #13 and #14; tag `v1.7.0`; SPEC.md sections 4/5 and README.md
  updated. The older v1.6.2 release assets were not touched. Actions workflow
  green on the push.
- Owner should check next (using the `v1.7.0` release asset
  `MacOSTranslator-v1.7.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Preferences → Translation shows both preferred languages (defaults
     English + German); try setting both to the same language → the other one
     moves automatically, they are never equal; "Reset to defaults" restores
     English + German.
  3. Open both language dropdowns in the translator window → the two preferred
     languages are pinned at the top, then a divider, then all other
     languages; "Detect language" stays at the very top of the source
     dropdown.
  4. Click the small switch button next to the target dropdown → the target
     toggles between the two preferred languages and the current text is
     re-translated immediately; with the target on some other language, the
     first click jumps to the first preferred language.
  5. Switch so that source == target (e.g. German text, target toggled to
     German) → the calm grey "nothing to translate" info appears; with an AI
     key configured, the AI pane optimizes the text.
  6. The global shortcut (double Cmd+C on selected text) still translates into
     the FIRST preferred language.
  7. Issue #13 checklist on the same release: opening the window puts the
     cursor in the source box; after using controls (including the new switch
     button) focus returns to the source box; a selected result keeps focus.
  8. Menu bar bottom line and window title read **"MacOSTranslator 1.7.0
     (build 23)"**.
  9. On GitHub: release **`v1.7.0`** exists with the zip and `appcast.xml`
     assets (announcing build 23 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.7.0 block listing issues
     #13 and #14.

## Previous issue: #13 — Feature: focus the source text box when the translator window opens (and re-focus it after button/dropdown use) — **RELEASED as v1.7.0 (build 23), batched with issue #14, pending owner acceptance**

- Update (2026-12-28): the batched release has now been cut — issue #13 ships
  in **v1.7.0 (build 23)** together with issue #14 (see the current-issue
  section above). The owner acceptance checklist below applies to that
  release; the historical session notes are kept unchanged underneath.
- Status: implemented, tested, committed and pushed; CI green. **No version bump, no new tag,
  no GitHub Release, no appcast/CHANGELOG change in this session** — owner decision (option A
  after the agent flagged the conflict): the build number stays 22 because the repo's appcast
  test requires the committed `appcast.xml` to announce the same build number as the app, and
  `appcast.xml` must not be touched before the batch release. The unique, increasing build
  number and the MINOR version bump (**v1.7.0**) will be assigned once, when the batched
  release of issues #13 + #14 is cut in a follow-up session (SPEC.md sections 13 and 16).
  The issue stays open until the owner verifies its acceptance checklist on that release.
- What changed (plain language): when the translator window is opened or raised via the menu
  bar (menu item "Open Translator", clicking the menu bar icon, or the global shortcut), the
  source text box now has the keyboard cursor right away — typing works immediately without
  clicking into the field first. After using the window's controls (Translate, Clear, Copy,
  History, the ⇄ swap button, the AI pane toggle, or a language dropdown), focus returns to
  the source box automatically. **Important exception (owner-requested):** while translated
  text is selected in the result pane — auto-selected after the global shortcut trigger, or
  manually selected to copy it — focus STAYS on the result, so Cmd+C/Cmd+V keep acting on the
  selected translation. Clicking into any pane still works exactly as before, and the
  Preferences window and all other windows are unchanged.
- Code: new `SourceFocus.swift` — `SourceFocusRegistry` (a small focus dispatcher: the source
  box's text view registers itself whenever it enters a window; focus requests from the menu
  bar or the window's controls are deferred one tick so the triggering interaction finishes
  first, and remembered when the window content does not exist yet, so a freshly opened window
  still gets the focus; the owner-explicit exception rule `mayFocusSource(firstResponder:)`
  skips the focus move while the current first responder is a read-only text view with a
  non-empty selection — the result pane with selected text) and `SourceFocusTextView` (the
  source box's text view, reports its window attachment). `TranslatorView.swift` — the source
  box's `TextPane` gained `isFocusTarget: true` (its text view registers with the registry);
  a one-line `refocusSource()` helper is called after the Auto, Clear, Translate, swap, Copy
  and AI-toggle buttons, on History-sheet dismissal, on window appear, and on source/target
  language dropdown changes. **Pure refactor, no behavior change:** the four pane columns were
  extracted verbatim from the large view body into computed properties (`sourceColumn`,
  `swapGap`, `targetColumn`, `aiColumn`) because the added focus calls pushed the body
  expression past the Swift compiler's type-checking time limit (verified line-by-line against
  the previous version). `MacOSTranslatorApp.swift` — the app delegate requests focus in
  `openTranslator()` (menu item and shortcut trigger) and in `menuWillOpen` (menu bar icon).
  `project.pbxproj`: `SourceFocus.swift` added to the app and test targets; **build number
  deliberately left at 22** (see status). `SPEC.md` section 4 documents the new focus behavior.
- Tests: 4 new issue-#13 tests in `MacOSTranslatorTests.swift` — the exception rule (nil /
  non-text / editable-with-selection / read-only-without-selection first responders may yield
  focus; read-only WITH a non-empty selection must keep it), the registry end-to-end with a
  real (offscreen) window (selected result keeps focus; cleared selection → focus moves to the
  source box), the freshly-opened-window case (request made before the window content exists
  stays pending and is performed on registration), and a source-level guard (exactly the source
  box registers as focus target; all 10 view call sites + the app delegate's 2 request focus;
  the Preferences window references no focus code).
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass — BUILD SUCCEEDED.
  Full suite via `xcrun xctest` on the Release test bundle (`xcodebuild test` hangs in this
  sandbox, as in previous issues): **225 tests (221 previous + 4 new), only the known
  pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey` failure** (reads the real login
  Keychain; green on the clean CI runner — the Actions workflow is authoritative). One local
  run segfaulted flakily mid-suite; an immediate re-run was fully clean (sandbox flakiness,
  not reproducible). Built app's Info.plist carries 1.6.2 / 22 (unchanged, per owner decision).
- Release: **none this session** (batched release). No tag, no GitHub Release, no appcast
  refresh, no CHANGELOG line — all of that happens once when the v1.7.0 batch (issues #13 +
  #14) is cut in the follow-up session, which will also assign the next unique build number.
- Owner should check next (after the batched **v1.7.0** release is cut and installed):
  1. Open the translator from the menu bar → the source box shows the cursor immediately;
     typing works without clicking into the field.
  2. Close the window and open it again → focused again.
  3. Click Translate / Clear / Copy / History / ⇄ swap, or change a language dropdown → the
     source box is focused again afterwards.
  4. Trigger the global shortcut on selected text → the result is still preselected and
     focused for immediate Cmd+V (focus does NOT jump back to the source box).
  5. Manually select the translated text and copy with Cmd+C → still works, focus is not
     stolen.
  6. Manual translation while typing still auto-translates as before; the Preferences window
     and all other behavior are unchanged.
  7. On GitHub: the Actions workflow ran green on the push; the v1.7.0 release (cut later,
     batched with issue #14) carries the zip, appcast and CHANGELOG entries.

## Previous issue: #12 — Bug: a single word in the source box shows a red AI error instead of word alternatives (model answer not understood) — **IMPLEMENTED, released as v1.6.2 (build 22), pending owner acceptance**

- Status: implemented and released as **v1.6.2 (build 22)** — PATCH bump per
  SPEC.md section 16 (bug issue; issue #11 was already released separately as
  v1.6.1, build 21). Awaiting the owner's manual acceptance checklist on
  issue #12 (then close the issue on GitHub).
- What changed (plain language): previously, typing a single word (e.g.
  "warum" with target English) could show the red error **"The AI provider
  returned an answer that could not be understood. Please try again."** in the
  AI pane even though the provider had answered — smaller models often wrap
  the requested list of alternatives in an extra object (e.g.
  `{"alternatives": [...]}`) or use different key names, and the app accepted
  only one exact shape. Now the app understands all these variations: the
  alternatives list may be a bare array or wrapped in an object under a common
  key ("alternatives", "translations", "options", "words", "results", …),
  each entry's wording may be under "translation", "word", "text", or
  "alternative", and the usage note under "usage", "note", "context", or
  "nuance"; unusable entries are skipped, and only an answer with no usable
  alternative at all still shows the red error. The request now also asks the
  provider for strict JSON (`response_format: {"type": "json_object"}`,
  supported by Mistral, OpenAI, and OpenRouter). Sentence mode is unchanged
  (still the casual/professional pair — the {casual, professional} JSON
  contract is untouched), same-language word mode (issue #10 synonyms)
  benefits automatically, markdown code fences are still stripped, request and
  response bodies (they contain user text) are still never logged, and a
  garbled answer still never crashes. The issue-#11 behavior (target-language
  change re-translates) is untouched.
- Code: `AITranslationService.swift` — `AITranslationParser` word mode now goes
  through a tolerant `wordAlternatives(inJSONText:)` helper (bare array, array
  wrapped in an object under common container keys, or a single entry object;
  case-insensitive key matching; alternate wording/usage keys; invalid entries
  skipped; fail only when nothing usable remains); sentence mode keeps the
  {casual, professional} contract with only case-insensitive key lookup;
  `URLSessionAITranslationService` adds `"response_format": ["type":
  "json_object"]` to the chat-completions request body. `project.pbxproj`:
  MARKETING_VERSION 1.6.1 → 1.6.2, CURRENT_PROJECT_VERSION 21 → 22 (all four
  configurations).
- Tests: new issue-#12 section in `MacOSTranslatorTests.swift` — array wrapped
  under each common container key (+ fenced, + single-entry object), alternate
  entry keys with invalid entries skipped, case-insensitive keys, still-
  rejected garbage (wrapped-but-empty, object without array, non-JSON), the
  unchanged sentence-mode contract, an end-to-end wrapped word-mode answer
  through the real service (mock transport), `response_format` json_object in
  the request body, and a source-level guard (strict JSON requested, tolerant
  parser wired, bodies never logged). Bundle-version test expects 1.6.2 /
  build 22.
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass —
  BUILD SUCCEEDED; built app's Info.plist carries 1.6.2 / 22. Full suite via
  `xcrun xctest` on the Release test bundle: **221 tests, only the known
  pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey` failure**
  (reads the real login Keychain; green on the clean CI runner — the Actions
  workflow is authoritative). `appcast.xml` refreshed for 1.6.2 (build 22),
  EdDSA signature produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify` (a bogus signature fails verification, the real one
  passes).
- Release: GitHub Release **v1.6.2** with assets `MacOSTranslator-v1.6.2.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`, with
  plain-language notes; `CHANGELOG.md` 1.6.2 entry added; SPEC.md section 4
  updated. Actions workflow green on the push.
- Owner should check next (using the `v1.6.2` release asset
  `MacOSTranslator-v1.6.2.zip`, with an AI provider configured in
  Preferences → AI translation and the AI pane visible):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Type a single word (e.g. "warum", target English) → the AI pane shows the
     **alternative translations with usage notes** (e.g. "why" — neutral,
     "how come" — informal), **no red error**.
  3. Type a 1–2 word phrase → same behavior.
  4. Type a sentence → the stacked **Casual** / **Professional** sections are
     unchanged.
  5. Set source and target to the same language and type a single word →
     synonyms with usage notes still show (issue #10), header reads
     "EN → EN · optimize".
  6. Menu bar bottom line and window title read **"MacOSTranslator 1.6.2
     (build 22)"**.
  7. On GitHub: release **`v1.6.2`** exists with the zip and `appcast.xml`
     assets (announcing build 22 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.6.2 entry.

## Previous issue: #11 — Bug: changing the target language does not re-translate the current source text — **IMPLEMENTED, released as v1.6.1 (build 21), pending owner acceptance**

- Status: implemented and released as **v1.6.1 (build 21)** — PATCH bump per
  SPEC.md section 16 (bug issue). Awaiting the owner's manual acceptance
  checklist on issue #11 (then close the issue on GitHub).
- What changed (plain language): previously, changing the "Target language"
  dropdown kept the old translation on screen until you typed again, pressed
  Translate, or used the swap button. Now the text in the source box is
  translated again **immediately** into the newly selected target language —
  whenever the target changes in the window dropdown, and also when the
  preferred target language is changed in Preferences while the window is
  open. Any pending automatic (debounced) translation is cancelled first, so
  changing the target twice quickly always ends up in the **last** selected
  language. If the source box is empty, changing the target does nothing
  (issue #1 behavior unchanged). If the new target equals the source
  language (fixed or auto-detected), the calm grey info text from issue #10
  ("Source and target language are the same — nothing to translate offline.")
  is shown instead of translating — no engine call, no history entry. The
  AI pane keeps refreshing on target-language change exactly as before, and
  the swap button, Translate button, and auto-translate while typing are
  unchanged.
- Code: `TranslatorViewModel.swift` — `targetLanguage` gained a `didSet` that,
  for a non-empty source, cancels the pending debounced auto-translate and
  re-runs `translateNow()` immediately (which already handles the issue-#10
  same-language info state, so the two compose); a new
  `suppressTargetChangeTranslation` flag keeps the internal flows that assign
  the target themselves (`applyTriggeredText`, `swapLanguages`,
  `restoreFromHistory`) from triggering a second translation. The
  Preferences → window sink needs no change: it assigns `targetLanguage`, so
  the new behavior applies there automatically. `project.pbxproj`:
  MARKETING_VERSION 1.6.0 → 1.6.1, CURRENT_PROJECT_VERSION 20 → 21 (all four
  configurations).
- Tests: new issue-#11 section in `MacOSTranslatorTests.swift` — re-translate
  with the NEW target on target change, empty source → no call, pending
  debounced auto-translate cancelled, two quick changes → last language
  wins, target == detected source and target == fixed source → info state
  with no engine call, info state clears when the target changes to a
  different language again, Preferences preferred-target change
  re-translates the open window, swap still translates exactly once, and a
  source-level guard that the `didSet` wiring (guard, `debouncer.cancel()`,
  `translateNow()`) is in place. Two existing tests updated for the new
  behavior (`testSameLanguageInfoStateClearsWhenLanguagesDifferAgain` now
  awaits the automatic re-translation; the history-restore test changes the
  target while the source is empty). Bundle-version test expects
  1.6.1 / build 21.
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass —
  BUILD SUCCEEDED; built app's Info.plist carries 1.6.1 / 21. Full suite via
  `xcrun xctest` on the Release test bundle: **214 tests, only the known
  pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey` failure**
  (reads the real login Keychain; green on the clean CI runner — the Actions
  workflow is authoritative). `appcast.xml` refreshed for 1.6.1 (build 21),
  EdDSA signature produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify` (a bogus signature fails verification, the real one
  passes).
- Release: GitHub Release **v1.6.1** with assets `MacOSTranslator-v1.6.1.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`, with
  plain-language notes; `CHANGELOG.md` 1.6.1 entry added; SPEC.md sections 3/4
  and README.md updated. Actions workflow green on the push.
- Owner should check next (using the `v1.6.1` release asset
  `MacOSTranslator-v1.6.1.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Type text in the source box, wait for the translation, then change the
     **Target language** dropdown → the offline translation updates
     **immediately** to the new target language.
  3. Change the target language with an **empty** source box → nothing
     happens, no error.
  4. Change the target language **twice quickly** → the result reflects the
     last selected language.
  5. Set the target equal to the source language (e.g. English → English)
     → the calm grey **"Source and target language are the same — nothing
     to translate offline."** info text appears (no red error, no history
     entry); changing the target to a different language again translates
     normally.
  6. With an AI key configured, the AI pane still refreshes on
     target-language change.
  7. The ⇄ swap, the Translate button, and auto-translate while typing behave
     exactly as before.
  8. Change the preferred target language in Preferences while the window is
     open with text in the source box → the open window re-translates into
     the new preferred target immediately.
  9. Menu bar bottom line and window title read **"MacOSTranslator 1.6.1
     (build 21)"**.
  10. On GitHub: release **`v1.6.1`** exists with the zip and `appcast.xml`
     assets (announcing build 21 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.6.1 entry.

## Previous issue: #10 — same source and target language allowed (offline pane shows "nothing to translate", AI pane optimizes) — **ACCEPTED and CLOSED (2026-12-21)**

- Status: implemented and released as **v1.6.0 (build 20)** — MINOR bump per
  SPEC.md section 16 (feature issue). **Accepted by the owner and closed
  on GitHub** (state: closed, with an acceptance comment).
- What changed (plain language): the source and target language may now be
  set to the **same** language in the window dropdowns and in Preferences
  (the fixed source may equal the preferred target). When they match (fixed
  or auto-detected), the offline (Apple) pane no longer silently switches the
  target and no longer calls the translation engine — it shows a calm grey
  info text, **"Source and target language are the same — nothing to
  translate offline."** (no red error styling, no history entry; emptying
  the source still clears the pane immediately, issue #1). With an AI key
  configured, the AI pane treats same-language input as an **optimization**
  request: sentences get polished Casual/Professional versions, 1–2 words
  get wording options with usage notes (synonyms in the same language), and
  the AI pane header shows the mode, e.g. **"EN → EN · optimize"**. The
  **"Fallback target language" preference was removed** (Preferences UI,
  "Reset to defaults", SPEC.md section 5, README.md); a stored fallback value
  from older versions is simply ignored. Swapping two identical languages
  (⇄) is a no-op. Normal translation between different languages is
  unchanged.
- Code: `TranslatorViewModel.swift` — new `sameLanguageInfo` state +
  `sameLanguageInfoMessage`; `translateNow()` shows the info state and
  returns before any engine call when source == target; the silent
  `fallbackTarget` switch is gone; `swapLanguages()` uses the previous target
  when nothing is detected. `Preferences.swift` — `fallbackLanguage`, its
  UserDefaults key, both collision guards, and the reset entry removed.
  `PreferencesView.swift` — fallback picker removed; the fixed-source picker
  offers all languages; reset help texts updated. `AITranslationService.swift`
  — `AIPromptBuilder` gained the same-language optimize branch
  (`wordModeOptimizePrompt` / `sentenceModeOptimizePrompt`, identical JSON
  shapes, so parsing is unchanged). `AIPaneViewModel.swift` — `isSameLanguage`
  + `modeIndicator` ("EN → EN · optimize"). `TranslatorView.swift` — the
  offline box shows the info text in place of the placeholder (same grey
  styling); the AI pane header row shows the mode indicator.
  `project.pbxproj`: MARKETING_VERSION 1.5.0 → 1.6.0, CURRENT_PROJECT_VERSION
  19 → 20 (all four configurations).
- Tests: replaced the old same-language-fallback tests with issue-#10 tests —
  info state without engine call (fixed and auto-detected), no history entry,
  info clears when languages differ again or the source is emptied, debounced
  auto-translate shows the info state, shortcut-triggered same-language text
  shows the info state, preferences allow fixed source == target, legacy
  stored fallback ignored, swap with identical languages is a no-op,
  prompt builder optimize branch (word + sentence, JSON shapes unchanged),
  real service sends the optimize prompt for same-language input, AI pane
  mode indicator, and source-level guards (fallback fully removed; info state
  and optimize mode wired). Bundle-version test expects 1.6.0 / build 20.
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass —
  BUILD SUCCEEDED; built app's Info.plist carries 1.6.0 / 20. Full suite via
  `xcrun xctest` on the Release test bundle: **204 tests, only the known
  pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey` failure**
  (reads the real login Keychain; green on the clean CI runner — the Actions
  workflow is authoritative). `appcast.xml` refreshed for 1.6.0 (build 20),
  EdDSA signature produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify` (a bogus signature fails verification, the real one
  passes).
- Release: GitHub Release **v1.6.0** with assets `MacOSTranslator-v1.6.0.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`, with
  plain-language notes; `CHANGELOG.md` 1.6.0 entry added; SPEC.md sections 4/5
  and README.md updated. Actions workflow green on the push.
- Owner should check next (using the `v1.6.0` release asset
  `MacOSTranslator-v1.6.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. In the translator window, set source and target both to e.g. English,
     type a sentence → the offline box shows the calm grey **"Source and
     target language are the same — nothing to translate offline."** (no red
     error, no history entry); the target dropdown stays on English.
  3. With an AI key configured, the same input in the AI pane returns polished
     Casual/Professional versions, and the pane header reads
     **"EN → EN · optimize"**; a 1–2 word input returns wording options with
     usage notes.
  4. Preferences: a fixed source language equal to the preferred target is
     allowed; there is **no "Fallback target language" picker** anymore and
     the "Reset to defaults" text no longer mentions it.
  5. Different languages still translate normally; the ⇄ swap works, and
     swapping two identical languages changes nothing.
  6. Menu bar bottom line and window title read **"MacOSTranslator 1.6.0
     (build 20)"**.
  7. On GitHub: release **`v1.6.0`** exists with the zip and `appcast.xml`
     assets (announcing build 20 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.6.0 entry.

## Previous issue: #9 — AI word-alternatives list shows the usage note inline — **ACCEPTED and CLOSED (2026-12-20)**

- Status: implemented and released as **v1.5.0 (build 19)** — MINOR bump per
  SPEC.md section 16 (enhancement issue). **Accepted by the owner and closed
  on GitHub** (state: closed/completed, status: Done, with an acceptance
  comment). Next task: the highest-priority open issue chosen by the owner.
- What changed (plain language): in the AI pane's word mode (when the source
  text is 1–2 words), each alternative used to show the number and the
  translation on one line and the usage note ("general", "formal", …) on a
  separate line below, which wasted vertical space and looked cluttered. Now
  each alternative is one compact line — **"1. Done — general"** — with the
  number, the translation, and the usage note together, and the Copy button
  on the same row. Sentence mode (the stacked "Casual"/"Professional" sections)
  is unchanged, and the per-entry Copy buttons still copy just the
  translation.
- Code: `AIPaneViewModel.swift` — `AIPaneDisplaySection` gained
  `isWordAlternative` and `inlineLine` (builds "N. Translation — usage note",
  with no trailing dash when there is no note). `TranslatorView.swift` — the
  AI pane renders a word-mode section as a single `Text(section.inlineLine)`
  row with the shared `copyButton(for:)` helper on the same line; sentence
  mode keeps its stacked label/text layout. `project.pbxproj`:
  MARKETING_VERSION 1.4.0 → 1.5.0, CURRENT_PROJECT_VERSION 18 → 19 (all four
  configurations).
- Tests: `testAIPaneWordModeAlternativeRows` now also asserts the inline lines
  ("1. house — standard", "2. home — more personal, informal"); new
  `testAIPaneInlineLineFormatting` (inline line with/without a usage note,
  sentence sections are not word alternatives) and new source-level guard
  `testAIPaneWordAlternativesRenderInline` (the view renders
  `Text(section.inlineLine)` inside an `if section.isWordAlternative` branch,
  and the view model builds the " — usage" suffix); bundle-version test
  expects 1.5.0 / build 19.
- Verification: `xcodebuild build` and `build-for-testing` (Release) pass —
  BUILD SUCCEEDED; built app's Info.plist carries 1.5.0 / 19. Full suite via
  `xcrun xctest` on the Release test bundle: **203 tests, only the known
  pre-existing sandbox-only `testAIPaneDefaultServiceNeedsAKey` failure**
  (reads the real login Keychain; green on the clean CI runner — the Actions
  workflow is authoritative). `appcast.xml` refreshed for 1.5.0 (build 19),
  EdDSA signature produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify` (a bogus signature fails verification, the real one
  passes).
- Release: GitHub Release **v1.5.0** with assets `MacOSTranslator-v1.5.0.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`, with
  plain-language notes; `CHANGELOG.md` 1.5.0 entry added; SPEC.md section 4
  documents the inline usage note. Actions workflow green on the push.
- Owner should check next (using the `v1.5.0` release asset
  `MacOSTranslator-v1.5.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Configure an AI key (Preferences → AI translation), open the AI pane,
     and type a 1–2 word source text → each alternative shows as one line,
     e.g. **"1. Done — general"** (number, translation, usage note together),
     with the Copy button on the same row.
  3. Type a sentence instead → the stacked **Casual** / **Professional**
     sections look exactly as before.
  4. Each alternative's **Copy** button still copies just the translation.
  5. Menu bar bottom line and window title read **"MacOSTranslator 1.5.0
     (build 19)"**.
  6. On GitHub: release **`v1.5.0`** exists with the zip and `appcast.xml`
     assets (announcing build 19 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.5.0 entry.

## Previous issue: #5 + owner UI polish — **ACCEPTED and CLOSED (2026-12-20)**

Issue #5 (optional AI translation, with sub-issues #6–#8) and the follow-up UI
polish are **accepted by the owner and closed on GitHub** (state: completed,
with an acceptance comment on #5). Released as **v1.3.0** (builds 11–13, the
batched MINOR release of the AI feature) and **v1.4.0** (builds 15–18, the
owner-driven UI iterations: placeholder in the empty offline box, in-box
titles "Source text" / "offline translation", Copy inside the offline box at
top-right with spacing, aligned panes/placeholders/AI text). Next task: the
highest-priority open issue chosen by the owner.

### Closed issue: owner-requested UI polish — placeholder in the empty offline box + in-box titles and top-right Copy (v1.4.0, builds 15–18)

- Status: implemented and released as **v1.4.0** — MINOR bump per SPEC.md
  section 16 (improvement). Build 15 added the empty-box placeholder and moved
  Copy inside the box (bottom-right); **build 16** is a further owner-feedback
  iteration (version unchanged, only the build number increased; the assets on
  the `v1.4.0` release were replaced and the appcast re-signed, per SPEC.md
  section 13).
- What changed (plain language): while the offline translation box is empty it
  now shows a dark grey **"Offline translation appears here"** placeholder
  inside the box (aligned exactly like the source box's placeholder), and the
  **Copy button moved inside the offline box to its bottom-right corner**. The
  "Mac OS Offline Translation" caption stays in the line under the box. Copy
  behavior is unchanged (one click copies the translation, briefly shows
  "Copied", disabled while the result is empty).
- Code (build 15): `TranslatorView.swift` — placeholder `Text` in the offline
  box's `ZStack` shown when the output is empty (`.secondary` = dark grey, same
  8 pt insets as the source placeholder, non-hittable), and the Copy button
  moved from the footer line into a `.bottomTrailing` overlay inside the box.
- Code (build 16, further owner feedback): both Apple boxes now carry a small
  in-box title at the top-left inside the box, same formatting/position as the
  AI pane's "Casual"/"Professional" labels — **"Source text"** in the source
  box and **"offline translation"** in the offline box — and the offline box's
  **Copy button moved from the bottom-right corner to the top-right inside the
  box**, in the same header row as the "offline translation" title (like the
  AI sections' copy buttons). The "Mac OS Offline Translation" caption stays
  in the line under the box.
- Code (build 17, further owner feedback): all in-box title rows now share one
  fixed height (`inBoxTitleHeight` = 24); the offline box's title row now
  keeps **8 pt of space to the right inner box frame** for its Copy button
  (like the AI sections' copy buttons).
- Code (build 18, further owner feedback): real AI content (loading indicator,
  error, Casual/Professional sections) now starts at the very top of the AI
  box, so the **AI inline text aligns with the inline text of the source and
  offline boxes**; only the empty-source placeholder "AI translation appears
  here" sits below an empty title row of the same fixed height (24), so it stays
  aligned with the other boxes' placeholders. `project.pbxproj`
  CURRENT_PROJECT_VERSION 17 → 18 (version stays 1.4.0).
- Tests: guard `testBoxesHaveInBoxTitlesAndTopRightCopyButton` extended
  (shared `inBoxTitleHeight`, empty title row above the AI placeholder,
  trailing 8 pt padding on the offline title row); bundle-version test expects
  1.4.0 / build 18.
- Verification: `xcodebuild build-for-testing` (Release) passes; full suite
  **201 tests**, only the known pre-existing sandbox-only
  `testAIPaneDefaultServiceNeedsAKey` failure (reads the real login Keychain;
  green on the clean CI runner). `appcast.xml` re-signed for 1.4.0 (build 18),
  signature verified with `sign_update --verify`.
- Release: GitHub Release **v1.4.0** assets `MacOSTranslator-v1.4.0.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml` replaced
  for build 18; `CHANGELOG.md` gained "1.4.0 (build 16/17/18)" entries; SPEC.md
  section 4 updated (diagram + in-box titles + AI content alignment).
- Owner should check next (using the replaced `v1.4.0` release asset
  `MacOSTranslator-v1.4.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Open the translator with an empty source box → the offline box on the
     right shows the dark grey **"Offline translation appears here"**
     placeholder, and both Apple boxes show their in-box titles: **"Source
     text"** top-left inside the source box, **"offline translation"** top-left
     inside the offline box.
  3. The **Copy** button sits **inside the offline box at its top-right**
     corner, on the same row as the "offline translation" title, with a small
     gap (8 pt) to the right inner box frame — like the AI copy buttons
     (greyed out while empty); after translating, one click copies and briefly
     shows "Copied". The line under the box still reads "Mac OS Offline
     Translation".
  4. With an empty source box, the placeholder **"AI translation appears
     here"** in the AI pane starts at exactly the same height as the
     placeholders in the source and offline boxes.
  5. With text in the source box, the AI content (the **"Casual"** section and
     its text) starts at the very top of the AI box, so the AI inline text is
     at the same height as the inline text of the source and offline boxes.
  6. Menu bar bottom line and window title read **"MacOSTranslator 1.4.0
     (build 18)"**.
  7. On GitHub: release **`v1.4.0`** has the replaced zip and `appcast.xml`
     assets (announcing build 18 with a valid signature); the Actions workflow
     ran green; `CHANGELOG.md` has the 1.4.0 entries.

## Previous issue: owner-reported follow-up on update checks — run the automatic update check right after app launch

- Status: implemented and released as **v1.3.1 (build 14)** — PATCH bump per
  SPEC.md section 16 (bug fix).
- What changed (plain language): previously the automatic update check only ran
  on Sparkle's regular (daily) schedule, so opening the app did **not** trigger
  a check and a freshly published version could go unnoticed. Now, a few
  seconds after every app launch, the app runs an automatic update check (when
  "Check for updates automatically" is on); if a new version is detected, the
  install/skip popup appears right away. Manual "Check for updates now" and the
  Preferences "Install update" button are unchanged, and there is still no
  silent auto-install (issues #4/#5 behavior kept).
- Code: `SparkleUpdateController` (in `SparkleUpdater.swift`) now schedules a
  background update check ~5 s after the updater starts, gated on
  `automaticallyChecksForUpdates` and on no check already running. The check
  goes through the existing `UpdatePromptUserDriver`, so a detected update shows
  the same popup as before.
- Tests: new guard `testLaunchUpdateCheckIsScheduled` (launch check scheduled,
  runs as a background check, respects the auto-check toggle, delayed until
  after launch); bundle-version test now expects 1.3.1 / build 14.
- Verification: `xcodebuild build` (Release) passes. Full suite: **200 tests,
  0 failures from this change** — the single failing test
  (`testAIPaneDefaultServiceNeedsAKey`, AI pane from issue #5) also fails on
  clean HEAD in this sandbox (it expects no network; the sandbox has network),
  so it is pre-existing and unrelated; CI on GitHub runners is authoritative.
  The committed `appcast.xml` announces 1.3.1 (build 14) with a valid EdDSA
  signature (`sign_update`, verified with `sign_update --verify`).
- Release: GitHub Release **v1.3.1** with assets `MacOSTranslator-v1.3.1.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`;
  `CHANGELOG.md` 1.3.1 entry added; README.md and SPEC.md section 5 updated.
- Owner should check next (using the `v1.3.1` release asset
  `MacOSTranslator-v1.3.1.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Quit the app, publish/point at a newer appcast version, relaunch the app →
     within a few seconds after opening, the install/skip popup must appear
     automatically (no manual check needed).
  3. With the current feed (no newer version), launching shows no popup and
     "Check for updates now" still reports up to date.
  4. Menu bar bottom line and window title read **"MacOSTranslator 1.3.1
     (build 14)"**.
  5. On GitHub: release **`v1.3.1`** exists with the zip and `appcast.xml`
     assets; the Actions workflow ran green; `CHANGELOG.md` has the 1.3.1
     entry.

## Previous issue: #5 — optional AI translation (parent issue; batched MINOR release v1.3.0, builds 11–13)

- Status: implemented and released as **v1.3.0** — the single MINOR batch bump
  for the whole AI feature per SPEC.md section 16 batching (the sub-issues
  #6/#7/#8 were built and re-released under `v1.2.2` builds 8–10; the parent
  session performed the one-time version bump to 1.3.0). Build 11 was the initial
  1.3.0 release; **builds 12 and 13** are owner-feedback UI iterations on issue #5
  (version unchanged, only the build number increased; the assets on the
  `v1.3.0` release were replaced and the appcast re-signed, per SPEC.md
  section 13).
- UI iteration (build 12, plain language): each pane is now a column with its
  own header row, so all headers, text boxes, and footers sit at the same
  height — source language dropdown (+ "Auto") above the source box, target
  language dropdown above the offline box, and the "AI" button at the right
  edge of that header. The swap arrows (⇄) sit directly above the divider
  between the source and the offline target pane. The offline box has its own
  description ("Mac OS Offline Translation") and an in-box Copy button at the
  top-right (same pattern as the AI sections); the Copy button at the bottom
  window edge was removed (History stays in the offline pane's footer). The
  AI pane shows provider + model underneath the box, next to the "Sent to
  <provider> — not offline." line. Header controls use fixed widths, so
  opening the AI pane (window grows ~700 → ~1050 pt) never resizes or shifts
  the buttons — only the text boxes adjust.
- Code (build 12): `TranslatorView.swift` restructured into per-pane columns
  (fixed header height 26, fixed-width pickers, swap button overlaid on the
  source/target divider, AI toggle at the right edge of the target header,
  in-box Copy + description in the offline box, AI provider/model line
  moved to the bottom of the AI pane); one new source-level guard test
  (`testTranslatorViewUsesAlignedPerPaneColumns`).
- Code (build 13, further owner feedback): divider lines between the panes
  removed and replaced by equal fixed 24 pt gaps (`gapWidth`); swap arrows
  centered above the first gap; History button moved into the source footer
  between Clear and Translate; "Mac OS Offline Translation" label + Copy
  button moved to a bottom line under the offline box (same place as the AI
  pane's bottom line, fixed footer height 24); language pickers widened to a
  fixed 250 pt so the full text is visible; the layout guard test updated.
  `project.pbxproj` CURRENT_PROJECT_VERSION 12 → 13 (version stays 1.3.0);
  bundle-version test expects 1.3.0 / build 13; SPEC.md section 4 documents
  the layout; `appcast.xml` announces 1.3.0 (build 13) with a new verified
  EdDSA signature; `CHANGELOG.md` gained "1.3.0 (build 13)" entries.
- Verification: `xcodebuild build` / `build-for-testing` (Release) — BUILD
  SUCCEEDED; built app's Info.plist carries 1.3.0 / 12. Full suite via
  `xcrun xctest` on the Release test bundle: **199 tests, 198 green** — the
  only local failure is the pre-existing `testAIPaneDefaultServiceNeedsAKey`,
  which reads the REAL login Keychain (the owner's stored Mistral key now
  exists on this machine, so the sandbox's network-less request fails with
  requestFailed instead of noAPIKey); the test is unchanged and passes on the
  clean CI runner — the Actions workflow is the authoritative result.
- Release: GitHub Release **v1.3.0** assets `MacOSTranslator-v1.3.0.zip` (app +
  `Install-Update.command` + `README.md`) and `appcast.xml` were replaced
  for build 12; Actions workflow green on the push.
- What changed in this batch release (plain language): the app now offers an
  **optional** AI translation next to the built-in, fully offline Apple
  translation. Without an API key the app is exactly as before — fully
  offline, no AI UI anywhere. With a key configured in Preferences → AI
  translation (stored only in the Mac's Keychain), the translator window gains
  an "AI" button and a clearly labeled third pane ("Sent to <provider> — not
  offline.") showing Casual/Professional versions for sentences or a list of
  alternatives with usage notes for 1–2 words. Errors (wrong key, offline,
  quota) appear as a clear message in the pane; the Apple translation is never
  affected. See the issue #6/#7/#8 sections below for the details of each
  part.
- Code/docs in this session: `project.pbxproj` MARKETING_VERSION 1.2.2 → 1.3.0,
  CURRENT_PROJECT_VERSION 10 → 11 (all four configurations); the bundle-version
  test updated to expect 1.3.0 / build 11; SPEC.md sections 1/2 now state the
  offline-by-default promise with the optional, clearly labeled AI provider;
  README.md intro and feature list updated the same way; `appcast.xml`
  refreshed to announce 1.3.0 (build 11) with a new EdDSA signature;
  `CHANGELOG.md` gained the 1.3.0 batch block.
- Verification: `xcodebuild build` (Release) — **BUILD SUCCEEDED**; built app's
  Info.plist carries `CFBundleShortVersionString = 1.3.0`, `CFBundleVersion =
  11`. Full test suite via `xcrun xctest` on the Release test bundle:
  **198 tests green, 0 failures** (CI runs `xcodebuild test` on GitHub runners;
  in this sandbox the `xcodebuild test` agent process hangs in a kernel
  `open()` on repo files, so `xcrun xctest` on the Release bundle is the local
  equivalent, as in previous issues). The committed `appcast.xml` announces
  1.3.0 (build 11) with a valid EdDSA signature (produced with
  `sign_update --ed-key-file` and verified with `sign_update --verify`).
- Release: GitHub Release **v1.3.0** with assets
  `MacOSTranslator-v1.3.0.zip` (app + `Install-Update.command` + `README.md`)
  and `appcast.xml`, with plain-language release notes; Actions workflow green
  on the push.
- Owner should check next (using the `v1.3.0` release asset
  `MacOSTranslator-v1.3.0.zip`) — the acceptance checklist of issue #5:
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Without an API key: the app behaves exactly as before — two panes only,
     no AI UI anywhere, fully offline.
  3. Preferences → AI translation → save a key → the translator window gains the
     **"AI" button** and a **third pane** (window wider, ~1050 pt); "AI" hides
     it again; the choice survives relaunch.
  4. Type a sentence → stacked **Casual** / **Professional** sections with
     working copy buttons; type 1–2 words → the **alternatives list with usage
     notes**. Changing the target language re-requests the AI translation.
  5. Wrong key or offline → a clear message in the third pane; the Apple
     translation keeps working instantly.
  6. The line under the third pane reads "Sent to <provider> — not offline."
  7. Menu bar menu bottom line and window title read
     **"MacOSTranslator 1.3.0 (build 13)"**.
  8. Layout (builds 12–13): source dropdown + Auto sit above the source box,
     the target dropdown above the offline box, the **AI** button at the
     right edge of that header, and the **⇄ swap arrows centered above the
     gap** between source and offline box. All text boxes (with the AI pane
     open) start AND end at the same height, with **equal gaps** between them
     and **no divider lines**. The source footer reads detected language +
     character count on the left, then **Clear, History, Translate**. The
     offline box has a bottom line underneath: **"Mac OS Offline
     Translation"** on the left, **Copy** on the right. The AI pane shows
     **provider + model** underneath its box, next to "Sent to <provider> —
     not offline." The language dropdowns are wide enough to show the full
     text (e.g. "Detect language"). Opening/closing the AI pane widens the
     window (~700 ↔ ~1050 pt) but the header buttons keep their size and
     position — only the text boxes adjust.
  9. On GitHub: release **`v1.3.0`** has the replaced zip and `appcast.xml`
     assets (announcing build 13 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.3.0 block and the build
     12/13 entries.

## Previous issue: #8 — third AI pane in the translator window (sub-issue of #5; released under v1.2.2, build 10)

- Status: implemented and released as **v1.2.2 (build 10)** — re-release under
  the existing tag `v1.2.2` per the issue's instruction ("No version bump
  here — the batch version bump (v1.3.0) happens once at the parent issue
  #5; during work only the build number increases") and SPEC.md section 13.
- What changed (plain language): when an AI provider is configured in
  Preferences (an API key is stored in the Keychain) and the pane is switched
  on, the translator window now shows a **third pane on the right** with the
  AI translation. The window grows from about 700 to about 1050 pt wide (it
  stays resizable and still remembers its position), and an **"AI" button** in
  the top bar shows or hides the pane — the choice is remembered across
  launches (default: on; "Reset to defaults" does not touch it). The pane has
  a small header with the provider and the selected model, shows a loading
  indicator while the answer is on its way, and then shows either two stacked
  **Casual** and **Professional** sections (for a sentence) or a **list of
  alternative translations with usage notes** (for one or two words). Every
  part is selectable and has its own copy button. AI errors appear as a clear
  plain-language message inside the pane; with an empty source box the pane
  shows "AI translation appears here". A small line under the pane reads
  "Sent to <provider> — not offline." The two Apple panes are completely
  unchanged and update instantly — the AI pane never blocks them. Without a
  stored API key there is no AI UI anywhere in the app.
- Code: new `AIPaneViewModel.swift` (compiled into app and test targets):
  `AIPaneLayout` (window widths 700/1050), `AIPaneDisplaySection`/
  `AIPaneCopyTarget` (the labeled, copyable sections of the pane),
  `SettingsBackedAITranslationService` (reads provider/base URL/model at
  request time, so Preferences changes apply live), and the
  `@MainActor AIPaneViewModel` (visibility = key configured AND toggle on,
  debounced requests through the issue-#7 service, stale-answer guard,
  empty-source clearing, per-section copy, plain-language error display).
  `TranslatorView.swift`: the "AI" toggle button (only when configured), the
  third pane (`AIPaneView`: header, spinner, sections/alternatives with copy
  buttons, error, placeholder, privacy line), live sync of source text and
  languages into the pane, and the window resize between ~700/~1050 pt;
  `TranslatorWindowContent` sizes the window for two or three panes.
  `Preferences.swift`: new persisted `aiPaneVisible` toggle (default on, not
  reset by "Reset to defaults"). `MacOSTranslatorApp.swift` uses
  `TranslatorWindowContent`. `project.pbxproj`: new file added to both
  targets, `CURRENT_PROJECT_VERSION` 9 → 10 (version stays 1.2.2).
- Tests: 14 new issue-#8 tests — visibility requires key + toggle (default
  on), toggle persistence across relaunch and reset leaving it unchanged,
  request on input change with language names + loading state + stored
  result, empty source clears and sends nothing (in-flight cancelled), hidden
  pane sends no requests, plain-language error display, stale answers dropped,
  sentence-mode sections (Casual/Professional), word-mode alternative rows
  with usage notes, per-section copy to the clipboard, window widths
  700/1050, header + privacy-line wording, the settings-backed default service
  answering "no API key" without network, and a source-level guard that the
  translator view really wires the gated pane (toggle, header, spinner,
  error, placeholder, selectable copyable sections, privacy line, window
  resize). The issue-#6 guard was updated to the new contract (the window now
  references the AI settings but must gate the pane on a stored key); the
  bundle-version test now expects 1.2.2 / build 10.
- Verification: `xcodebuild build` (Release) passes — **BUILD SUCCEEDED**. Full
  test suite via `xcrun xctest` on the Release test bundle: **198 tests green,
  0 failures** (184 previous + 14 new; the previously failing appcast test is
  green again after the appcast refresh). The committed `appcast.xml`
  announces 1.2.2 (build 10) with a valid EdDSA signature (produced with
  `sign_update --ed-key-file` and verified with `sign_update --verify`). The
  built Release .app's Info.plist carries `CFBundleShortVersionString = 1.2.2`
  and `CFBundleVersion = 10`.
- Release: GitHub Release **v1.2.2** assets `MacOSTranslator-v1.2.2.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml` were
  replaced for build 10; `CHANGELOG.md` gained a "1.2.2 (build 10)" entry;
  SPEC.md sections 4 and 5 document the third pane. Actions workflow green on
  the push.
- Owner should check next (using the replaced `v1.2.2` release asset
  `MacOSTranslator-v1.2.2.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Without an API key: the translator has exactly **two panes** and no AI
     UI anywhere.
  3. Preferences → AI translation → save a key → the translator window gains
     an **"AI" button** in the top bar and a **third pane**; the window is
     wider (~1050 pt). Click "AI" → back to two panes (~700 pt); quit and
     relaunch → the choice is remembered.
  4. Type a sentence → the third pane shows stacked **Casual** and
     **Professional** sections, each with a working **Copy** button; while
     waiting, a loading indicator shows and the Apple translation is instant
     as before.
  5. Type 1–2 words → the pane shows the **alternatives list with usage
     notes** and per-row copy buttons.
  6. With a wrong key → a clear message appears in the third pane; the Apple
     translation is unaffected.
  7. The line under the third pane reads "Sent to <provider> — not offline."
  8. Menu bar menu bottom line and window title still read
     **"MacOSTranslator 1.2.2 (build 10)"**.
  9. On GitHub: release **`v1.2.2`** has the replaced zip and `appcast.xml`
     assets (announcing build 10 with a valid signature); the Actions
     workflow ran green; `CHANGELOG.md` has the 1.2.2 build 10 entry.

## Previous issue: #7 — AI service layer (sub-issue of #5; no version bump, build 9)

- Status: implemented and released as **v1.2.2 (build 9)** — re-release under
  the existing tag `v1.2.2` per the issue's instruction ("No version bump
  here — the batch version bump (v1.3.0) happens once at the parent issue
  #5; during work only the build number increases") and SPEC.md section 13.
- What changed (plain language): the app now has the internal "service layer"
  that talks to the AI provider configured in Preferences (issue #6). It is
  not visible in the UI yet — the AI pane itself arrives with parent issue #5.
  - **Two prompts:** a source text of one or two words asks the AI for a list
    of alternative translations, each with a short usage note (register,
    context, nuance); anything longer asks for a casual and a professional
    version. Both prompts include the source language (detected, or "auto"),
    the target language, and the text, and demand a JSON-only answer.
  - **Defensive JSON parsing:** the answer is parsed strictly as the requested
    JSON shape; anything unreadable becomes a generic "could not be
    understood" error in the pane — never a crash.
  - **Debounce + cancel:** a request is sent about 1 second after typing
    stops; whenever the text changes, any in-flight request is cancelled.
  - **Clear errors:** invalid API key (401/403), no internet connection,
    rate limit/quota reached (429), and a generic failure message — in plain
    language. The API key is read only from the macOS Keychain and is never
    logged (nor is the Authorization header). Without a stored key, no request
    is made at all.
  - The built-in Apple translation is a separate code path and is completely
    unaffected by any AI error (guarded by a source-level test).
- Code: new `AITranslationService.swift` (compiled into app and test targets):
  `AITranslationMode` (the 1-2-words rule, pure), `AIPromptBuilder` (both
  prompts, pure), `AITranslationParser` (defensive JSON parsing, pure),
  `AIResponseHandler` (401/403/429/network/other error mapping, pure),
  `AITransport`/`AITransportTask` protocols + real `URLSessionTransport`, the
  `AITranslationServing` protocol, the real
  `URLSessionAITranslationService` (POST `<base URL>/chat/completions`, key
  from the Keychain only), and `DebouncedAITranslationService` (~1 s debounce,
  cancels in-flight on text change). `project.pbxproj`: new file added to both
  targets, `CURRENT_PROJECT_VERSION` 8 → 9 (version stays 1.2.2).
- Tests: 13 new issue-#7 tests — the 1-2-words mode rule, both prompts' content
  and JSON shape, word/sentence JSON parsing incl. code-fence stripping and
  rejection of unparseable answers, the error mapping (401/403/429/network/
  500/unparseable), no key → no request at all, the request shape (URL,
  bearer key from the Keychain, model, prompt), task cancellation, debounce
  firing once with in-flight cancel on text change, debounce cancel preventing
  the request, and a source-level guard that the key is only read from the
  Keychain (never UserDefaults, never hardcoded, never logged) and that the
  Apple translation path does not reference the AI service. The bundle-version
  test now expects 1.2.2 / build 9.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) pass —
  **184 tests green, 0 failures** (171 previous + 13 new). The committed
  `appcast.xml` announces 1.2.2 (build 9) with a valid EdDSA signature
  (produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify`). The built Release .app's Info.plist carries
  `CFBundleShortVersionString = 1.2.2` and `CFBundleVersion = 9`.
- Release: GitHub Release **v1.2.2** assets `MacOSTranslator-v1.2.2.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml` were
  replaced for build 9; `CHANGELOG.md` gained a "1.2.2 (build 9)" entry.
  Actions workflow green on the push.
- Owner should check next (using the replaced `v1.2.2` release asset
  `MacOSTranslator-v1.2.2.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Nothing looks different — this issue only added the internal AI service
     layer; the translator still has exactly two panes and the built-in Apple
     translation works exactly as before, fully offline.
  3. Menu bar menu bottom line and window title still read
     **"MacOSTranslator 1.2.2 (build 9)"**.
  4. On GitHub: release **`v1.2.2`** has the replaced zip and `appcast.xml`
     assets (announcing build 9 with a valid signature); the Actions workflow
     ran green; `CHANGELOG.md` has the 1.2.2 build 9 entry.

## Previous issue: #6 — AI provider settings in Preferences (sub-issue of #5; no version bump, build 8)

- Status: implemented and released as **v1.2.2 (build 8)** — re-release under
  the existing tag `v1.2.2` per the issue's instruction ("No version bump
  here — the batch version bump (v1.3.0) happens once at the parent issue
  #5; during work only the build number increases") and SPEC.md section 13.
- What changed (plain language): Preferences gained an **"AI translation"**
  section where the user sets up their own AI provider for the optional AI
  pane of parent issue #5:
  - **Provider preset dropdown:** Mistral, OpenAI, OpenRouter (which also
    provides Claude models), or Custom. Each preset prefills the base URL
    (Mistral `https://api.mistral.ai/v1`, OpenAI `https://api.openai.com/v1`,
    OpenRouter `https://openrouter.ai/api/v1`); Custom lets the user type any
    OpenAI-compatible address. All presets use the same OpenAI-compatible
    Chat Completions code path.
  - **API key field:** masked (secure) field with a Show/Hide toggle. "Save
    key" stores it in the **macOS Keychain only** — never in plain-text
    preferences, never logged, never committed; "Remove key" deletes it. The
    key survives app relaunches.
  - **Model picker:** after saving provider + key, the app fetches the
    provider's model list (`GET <base URL>/models`) and shows it in a dropdown;
    the choice is persisted. If the fetch fails (wrong key, unreachable
    provider), a clear error is shown and the model falls back to a free-text
    field.
  - **Privacy note** in the section, exactly as the issue requires: "When
    the AI pane is visible, the text you type is sent to the selected
    provider. The built-in Apple translation always stays fully offline on
    your Mac."
  - **"Reset to defaults"** resets provider/base URL/model but does NOT
    delete the stored API key.
  - Without a key in the Keychain the feature counts as "not configured" and
    no AI UI exists anywhere in the app (source-guarded: the translator
    window and app entry point do not reference the AI settings).
- Code: new `AIProviderSettings.swift` (compiled into app and test targets):
  `AIProviderPreset` (preset → base URL mapping, pure), `AIKeychainStoring`
  protocol + real `KeychainAIKeyStore` (Security framework, generic-password
  item), `AIModelListParser` (pure JSON parsing of the OpenAI-compatible
  `/models` response), `AIModelListFetching` protocol + real
  `URLSessionModelListFetcher` (GET `<base URL>/models` with bearer key), and
  the `@MainActor AIProviderSettings` observable model persisting
  provider/base URL/model in UserDefaults (the key never touches
  UserDefaults). `PreferencesView.swift` gained the "AI translation" section
  and the reset wiring. `project.pbxproj`: new file added to both targets,
  `CURRENT_PROJECT_VERSION` 7 → 8 (version stays 1.2.2).
- Tests: 10 new issue-#6 tests — preset→URL mapping, provider/base URL/model
  persistence across reload, Keychain round-trip through the settings model
  (save → configured, survives "relaunch", remove → off) plus a guard that the
  key never lands in UserDefaults, empty-key/failed-save rejection,
  model-list parsing (sorted IDs, malformed rejected), model fetch success
  (dropdown populated, first model preselected, choice persists) and failure
  (clear error + free-text fallback), reset-keeps-the-key, a "no key ⇒ no AI
  pane anywhere" source guard, and a source-level guard that the Preferences
  section is fully wired (preset picker, base URL field, secure field +
  show/hide, Save/Remove key, model picker + free-text fallback, privacy
  note) and that the reset does not call the Keychain delete. The
  bundle-version test now expects 1.2.2 / build 8.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) pass —
  **171 tests green, 0 failures** (161 previous + 10 new). The committed
  `appcast.xml` announces 1.2.2 (build 8) with a valid EdDSA signature
  (produced with `sign_update --ed-key-file` and verified with
  `sign_update --verify`). The built Release .app's Info.plist carries
  `CFBundleShortVersionString = 1.2.2` and `CFBundleVersion = 8`.
- Release: GitHub Release **v1.2.2** assets `MacOSTranslator-v1.2.2.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml` were
  replaced for build 8; `CHANGELOG.md` gained a "1.2.2 (build 8)" entry;
  SPEC.md section 5 documents the new Preferences section. Actions workflow
  green on the push.
- Owner should check next (using the replaced `v1.2.2` release asset
  `MacOSTranslator-v1.2.2.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Preferences → **AI translation**: with no key stored there is no AI UI
     anywhere else in the app (the translator still has exactly two panes).
  3. Pick a provider preset → the base URL fills in automatically (Mistral
     `https://api.mistral.ai/v1`, OpenAI `https://api.openai.com/v1`,
     OpenRouter `https://openrouter.ai/api/v1`); pick **Custom** → you can
     type any address.
  4. Type an API key → it is masked; use **Show** to reveal it while typing.
     Click **Save key** → the key is stored in the Mac's Keychain (check:
     Keychain Access → login keychain → "MacOSTranslator"; it is NOT visible
     in plain text anywhere in the app). Quit and relaunch → still stored.
  5. After saving the key, the model dropdown loads the provider's models;
     pick one → persists across relaunch. With a wrong key or an unreachable
     Custom address, a clear red error appears and the model field becomes
     free text.
  6. **Remove key** deletes it from the Keychain; **Reset to defaults**
     resets provider/base URL/model but keeps a stored key.
  7. Menu bar menu bottom line and window title still read
     **"MacOSTranslator 1.2.2 (build 8)"**.
  8. On GitHub: release **`v1.2.2`** has the replaced zip and `appcast.xml`
     assets (announcing build 8 with a valid signature); the Actions workflow
     ran green; `CHANGELOG.md` has the 1.2.2 build 8 entry.

## Previous issue: owner-reported follow-up to #4 — update popup missing; show install/skip popup on detection and an install button in Preferences

- Status: implemented and released as **v1.2.2 (build 7)** — PATCH bump per
  SPEC.md section 16 (bug fix).
- What changed (plain language): whenever an update check — automatic in the
  background or via "Check for updates now" — finds a new version, a **popup
  window now appears immediately** (the app is brought to the front) telling
  the user the new version and asking **Install Update** or **Skip This
  Version**. When a newer version has been detected, Preferences → Updates
  additionally shows an **"Install update vX.Y.Z (build N)"** button that
  triggers the installation directly. Previously Sparkle's own dialog was
  shown behind other windows for this menu bar app, so no prompt was ever
  noticed and no install button existed. There is still **no silent
  auto-install** (issue #4): the update installs only via the user's click.
- Code: a new `UpdatePromptUserDriver` in `SparkleUpdater.swift` wraps Sparkle's
  standard driver and replaces only the "update found" step with our own popup
  (NSAlert with Install/Skip, app activated); all download/install progress UI
  still comes from Sparkle's standard driver. The found update is recorded in a
  new Sparkle-free `PendingUpdateStore` (`UpdateSettings.swift`), which drives
  both the popup buttons and the Preferences install button; the Updates
  section in `PreferencesView.swift` gained the "Install update …" button.
  `SparkleUpdateController` now creates the `SPUUpdater` directly with the
  custom driver and still forces `automaticallyDownloadsUpdates = false`.
- Tests: 4 new issue-#5 tests — pending-update install action runs exactly once,
  skip action runs exactly once, a newer found update replaces the pending one,
  and a source-level guard that the popup (NSAlert + Install/Skip + app
  activation) and the Preferences install button are wired; the version test
  now expects 1.2.2 / build 7; the shared-updater binding guard updated for the
  controller-based wiring.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) pass —
  **161 tests green, 0 failures**. The committed `appcast.xml` announces 1.2.2
  (build 7) with a valid EdDSA signature (`sign_update`, verified with
  `sign_update --verify`). The built Release .app's Info.plist carries
  `CFBundleShortVersionString = 1.2.2` and `CFBundleVersion = 7`.
- Release: GitHub Release **v1.2.2** with assets `MacOSTranslator-v1.2.2.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`;
  `CHANGELOG.md` 1.2.2 entry added; README.md and SPEC.md section 5 updated.
  Actions workflow green on the push.
- Owner should check next (using the `v1.2.2` release asset
  `MacOSTranslator-v1.2.2.zip`; to see the popup, publish/point at a newer
  appcast entry than the installed version):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. When a newer version is detected by the **automatic** check, a popup
     window appears in front asking **Install Update** / **Skip This Version**.
  3. Click **Check for updates now** in Preferences → Updates with a newer
     version available → the popup appears, and the Updates section also shows
     an **"Install update vX.Y.Z (build N)"** button that triggers the install.
  4. After clicking install and relaunching, the menu bar bottom line and
     window title read the NEW version, e.g. **"MacOSTranslator 1.2.2 (build 7)"**
     or newer.
  5. On GitHub: release **`v1.2.2`** exists with the zip and `appcast.xml`
     assets; the Actions workflow ran green; `CHANGELOG.md` has the 1.2.2
     entry.

## Previous issue: #4 — Bug: auto-install update quits the app but the old version relaunches; remove auto-install, keep auto-check with user-confirmed install

- Status: implemented and released as **v1.2.1 (build 6)** — PATCH bump per
  SPEC.md section 16 (bug issue). **Accepted by the owner and CLOSED on
  GitHub** (follow-up fixes shipped as v1.2.2 build 7 — visible install/skip
  popup + Preferences install button — and v1.3.1 build 14 — update check
  shortly after every app launch).
- What changed (plain language): the app still checks for new versions
  automatically, but it no longer installs them silently. When a new version is
  found, the standard Sparkle dialog appears and the update is applied only
  when the user clicks install there and relaunches — previously the
  auto-install quit the app but the old version came back, so the update never
  actually applied. Preferences → Updates no longer shows an "Install updates
  automatically" toggle; the auto-install option is permanently switched off
  inside the app at every launch (so even an earlier "automatically update and
  install" choice in Sparkle's first-run popup can no longer turn it on).
- Code: the "Install updates automatically" toggle was removed from the
  Updates section in `PreferencesView.swift` (caption now explains that an
  update installs only via the dialog's install button); `SparkleUpdater.swift`
  now forces `updater.automaticallyDownloadsUpdates = false` right after the
  updater is created; the `UpdateSettingsControlling` protocol in
  `UpdateSettings.swift` lost the auto-install property, and
  `UpdateSettingsDefaults.automaticallyDownloadsUpdates` is now `false`.
- Tests: the update-settings tests were updated to the new contract
  (auto-check toggle round-trips and reflects external changes; auto-install
  default is off), a new source-level guard `testAutoInstallIsRemovedAndPermanentlyOff`
  proves the Preferences view has no auto-install toggle and the Sparkle
  controller forces `automaticallyDownloadsUpdates = false`, and the
  bundle-version test now expects 1.2.1 / build 6.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) pass —
  **157 tests green** (155 previous passing + updated update-settings tests +
  the new issue-#4 guard; the only expected failures before the appcast
  refresh were the two appcast tests, green again after the signed appcast was
  regenerated). The committed `appcast.xml` announces 1.2.1 (build 6) with a
  valid EdDSA signature (produced with `sign_update` and verified with
  `sign_update --verify` against the private key stored outside the repo; the
  public key matches the `SUPublicEDKey` embedded in the app). The built
  Release .app's Info.plist carries `CFBundleShortVersionString = 1.2.1` and
  `CFBundleVersion = 6`.
- Release: GitHub Release **v1.2.1** with assets `MacOSTranslator-v1.2.1.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`;
  `CHANGELOG.md` 1.2.1 entry added; README.md "Automatic updates" section
  updated; SPEC.md section 5 gained the Updates row documenting auto-check +
  user-confirmed install. Actions workflow green on the push.
- Owner should check next (using the `v1.2.1` release asset
  `MacOSTranslator-v1.2.1.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Preferences → Updates: there is **no "Install updates automatically"
     toggle** anymore — only "Check for updates automatically" (on) and
     "Check for updates now"; the section still shows current and newest
     available version.
  3. When a newer release exists, wait for the automatic check (or click
     "Check for updates now") → the standard Sparkle dialog appears offering
     the update; the app must NOT quit or install by itself. Click **install**
     in the dialog → after relaunch the menu bar bottom line and window title
     read **"MacOSTranslator vX.Y.Z (build N)"** with the NEW version.
  4. Menu bar menu bottom line and window title bar read
     **"MacOSTranslator 1.2.1 (build 6)"**.
  5. On GitHub: release **`v1.2.1`** exists with the zip and `appcast.xml`
     assets; the Actions workflow ran green; `CHANGELOG.md` has the 1.2.1
     entry.

## Previous issue: #2 — Feature: macOS spell checking in the source text box

- Status: implemented and released as **v1.2.0 (build 5)** — MINOR bump per
  SPEC.md section 16 (feature issue).
- What changed: the source text box now uses the Mac's built-in spell checker,
  exactly like Notes, Mail, or Pages — misspelled words get a red squiggly
  underline while typing, and right-clicking an underlined word shows the
  system's correction suggestions in the context menu; picking one replaces the
  word. Nothing is ever replaced automatically by default. It works fully
  offline (system spell checker only, no third-party component). The
  translation (output) box is unchanged and never spell-checks.
- Spell-check language: follows the selected source language when one is set in
  the source dropdown; with "Detect language" the system detects the language
  automatically ("Automatic by Language").
- Preferences gained a **Text input** section with **Spell checking** (default:
  on) and **Autocorrection** (default: off; when on, behaves like in Notes).
  Both apply to the source box immediately, without restarting the app, and
  are restored by "Reset to defaults" (spell checking on, autocorrection off).
- Code: `SpellCheckLanguage` mapping in `SupportedLanguage.swift` (pure,
  unit-tested); two new persisted preferences in `Preferences.swift`; the
  source `TextPane` in `TranslatorView.swift` now sets
  `isContinuousSpellCheckingEnabled`, `isAutomaticSpellingCorrectionEnabled`,
  and the text's language attribute (live in `updateNSView`); the output
  pane explicitly passes spell checking off. 8 new unit tests: the
  source-language → spell-check-language mapping (incl. nil = automatic and
  unknown codes), every supported language covered, preference
  defaults/persistence/reset, and a source-level guard that the source pane
  gets the settings while the output pane does not and Preferences offers both
  toggles. The bundle-version test now expects 1.2.0 / build 5.
- Verification: `xcodebuild build` (Release) passes. Full test suite:
  **156 tests green, 0 failures** (148 previous + 8 new), run via
  `xcrun xctest` on the Release test bundle (156 tests, 0 failures in
  126 s). Note: in this sandbox the `xcodebuild test` agent process hangs in
  a kernel `open()` on repo files (environment quirk — the same suite runs
  green via `xcrun xctest`, and CI runs `xcodebuild test` on GitHub runners);
  the push's Actions workflow is the authoritative `xcodebuild test` result.
  The committed `appcast.xml` announces 1.2.0 (build 5) with a valid EdDSA
  signature (verified cryptographically against the `SUPublicEDKey` embedded
  in the app; the derived public key matches, and the signature is valid for
  the release zip).
- Release: GitHub Release **v1.2.0** with assets `MacOSTranslator-v1.2.0.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`;
  `CHANGELOG.md` 1.2.0 entry added; README.md documents the new Preferences
  toggles; SPEC.md sections 4 and 5 updated. Actions workflow green on the
  push.
- Owner should check next (using the `v1.2.0` release asset
  `MacOSTranslator-v1.2.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Open the translator and type a misspelled word in the source box → a red
     squiggly underline appears while typing.
  3. Right-click the underlined word → correction suggestions appear in the
     context menu; picking one replaces the word in the box.
  4. Nothing was replaced automatically (default). Preferences → Text input →
     turn **Autocorrection** on → typing a misspelled word now replaces it
     automatically, like in Notes. Turn it back off. Both toggles apply without
     restarting the app.
  5. Set the source language dropdown to e.g. German and type German text →
     spell checking follows German; set it back to "Detect language" → the Mac
     detects the language automatically. The translation box on the right
     never shows underlines.
  6. Menu bar menu bottom line and window title bar read
     **"MacOSTranslator 1.2.0 (build 5)"**.
  7. On GitHub: release **`v1.2.0`** exists with the zip and `appcast.xml`
     assets; the Actions workflow ran green; `CHANGELOG.md` has the 1.2.0
     entry.

## Previous issue: #1 — Bug: translated text remains after the source text is cleared

- Status: implemented and released as **v1.1.1 (build 4)** — PATCH bump per
  SPEC.md section 16 (bug issue).
- What changed: in the translator window, deleting all text from the source
  box now clears the translation box **immediately** (previously the last
  translation stayed visible until new text was typed). A pending automatic
  translation is cancelled when the source is emptied, and typing new text
  afterwards translates normally. The Clear button behaves as before.
- Code: one guard in `TranslatorViewModel.scheduleAutoTranslate()` — an empty
  source now cancels the pending auto-translate and clears the translation,
  detected language, and error state. 3 new unit tests cover it.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) pass —
  **148 tests green** (3 new issue-#1 tests: immediate clear on empty source,
  normal translation after re-typing, pending auto-translate cancelled on
  emptying; the bundle-version test updated to 1.1.1 / build 4). The committed
  `appcast.xml` announces 1.1.1 (build 4) with a valid EdDSA signature
  (verified cryptographically against the `SUPublicEDKey` embedded in the
  app; the derived public key matches).
- Release: GitHub Release **v1.1.1** with assets `MacOSTranslator-v1.1.1.zip`
  (app + `Install-Update.command` + `README.md`) and `appcast.xml`;
  `CHANGELOG.md` 1.1.1 entry added; Actions workflow green on the push.
- Owner should check next (using the `v1.1.1` release asset
  `MacOSTranslator-v1.1.1.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Open the translator, type some text, wait for the translation, then
     select all text in the source box and delete it → the right box must be
     **empty immediately** (this is the bug fix).
  3. Type new text afterwards → it translates normally.
  4. Menu bar menu bottom line and window title bar read
     **"MacOSTranslator 1.1.1 (build 4)"**.
  5. On GitHub: release **`v1.1.1`** exists with the zip and `appcast.xml`
     assets; the Actions workflow ran green; `CHANGELOG.md` has the 1.1.1
     line.

## CI note (M7 timeframe)

- The "Build and Test" workflow was red on every commit from M2 onward. Cause:
  the GitHub `macos-15` runner's **default Xcode is 16.4** (macOS 15 SDK),
  whose SDK exposes no accessible `TranslationSession` initializer and no
  titled `alert(_:item:…)` overload, while the app (and the local Xcode 27)
  use the macOS 26 SDK APIs (`init(installedSource:target:)`, titled item
  alert). Fix (CI-only, no app behavior change): the workflow now selects the
  newest installed Xcode on the runner (Xcode 26.3 was selected, macOS 26 SDK —
  the image ships several) before building, and the cut-chord warning alert was
  moved to the universally available `alert(isPresented:)` + `Alert(...)` form.
  Fixed in commit bd63e0a — workflow run green: BUILD SUCCEEDED, 121 tests,
  0 failures, TEST SUCCEEDED.

## Current milestone: M10 — Version display everywhere (incl. build number)

- Status: done, pending owner acceptance. Released as **v1.1.0, build 3**
  (same version tag `v1.1.0`, next unique build number per SPEC.md section 13;
  the v1.1.0 release's zip and appcast.xml assets were replaced and the new
  zip re-signed with `sign_update`, signature verified).
- What was built:
  - **Version + build string (M10):** the new `AppVersion.buildString` /
    `versionWithBuild` / `displayString` helpers read both the version
    (`CFBundleShortVersionString` = MARKETING_VERSION = 1.1.0) and the build
    number (`CFBundleVersion` = CURRENT_PROJECT_VERSION = **3**, bumped from
    2 in the Xcode project) from the app bundle and format them as
    "1.1.0 (build 3)".
  - **(a) Menu bar menu:** the bottom line now reads
    **"MacOSTranslator 1.1.0 (build 3)"** (was "MacOSTranslator 1.1.0").
  - **(b) Translator window title bar:** now **"MacOSTranslator 1.1.0 (build 3)"**
    (was "MacOSTranslator").
  - **(c) Preferences → Updates:** now shows **"Current version: 1.1.0 (build 3)"**
    and, once the update feed has been read, **"Newest available version: …"**
    from the appcast. The feed reading is a small Sparkle-free layer added to
    `UpdateSettings.swift`: `AppcastParser` parses the appcast XML and picks
    the newest item using Sparkle's comparison (version numerically, then build
    number), `AppcastFeedInfo` downloads the repo-hosted `appcast.xml`, and
    `UpdateFeedInfoModel` is the observable model the section binds to — behind
    a protocol, so tests use a mock and no network runs in the suite.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  **145 tests green** (10 new/updated M10 tests): version+build formatting,
  version and build read from the bundle Info.plist ("1.1.0" / "3"), the
  "0.0.0 (build 0)" fallback for a bundle without version keys, update
  comparison (1.10.0 beats 1.9.0 numerically, higher build wins on equal
  versions), appcast parsing (newest of several items, single item, malformed
  / empty / attribute-less feeds → nil), the committed `appcast.xml`
  announcing the current version AND build, the feed-info model with a mock
  (newest shown, nil when the feed is unavailable), and a source-level guard
  that all three UI places really use the version+build string. The built
  Release .app's Info.plist carries `CFBundleShortVersionString = 1.1.0` and
  `CFBundleVersion = 3`; the release zip's `sparkle:edSignature` was verified
  with `sign_update --verify`.
- Known issues:
  - The "Newest available version" line appears a moment after Preferences
    opens (it is read from the online feed); with no network it stays hidden —
    the current version line is always shown. This is by design.
  - The three version displays are visual — check them by hand with the
    replaced `v1.1.0` release asset.
  - Same earlier notes still apply (ad-hoc signing, on-device model download
    on first translation, Accessibility may need re-granting after replacing
    the app).
- Owner should check next (using the replaced `v1.1.0` release asset
  `MacOSTranslator-v1.1.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`).
  2. Menu bar icon → at the very bottom of the menu: **"MacOSTranslator 1.1.0
     (build 3)"** (greyed out).
  3. Open Translator → the window's title bar reads **"MacOSTranslator 1.1.0
     (build 3)"**.
  4. Preferences… → Updates: **"Current version: 1.1.0 (build 3)"**; after a
     moment **"Newest available version: 1.1.0 (build 3)"** appears (the feed
     currently announces this same build). The two toggles and "Check for
     updates now" still work as in M9.
  5. On GitHub: release **`v1.1.0`** has the replaced assets
     `MacOSTranslator-v1.1.0.zip` and `appcast.xml` (announcing build 3 with a
     valid signature); the committed `appcast.xml` on main matches; the
     Actions workflow ran green on the push; `CHANGELOG.md` has the 1.1.0
     build 3 note.

## Previous milestone: M9 — Automatic updates via Sparkle

- Status: done, pending owner acceptance. Released as **v1.1.0**.
- **M9 owner-reported bug (fixed within M9, version kept at 1.1.0):** on first
  launch Sparkle's popup asked how to handle updates and the owner chose
  "automatically update and install", but Preferences → Updates still showed
  both toggles OFF. Root cause: the Preferences toggles were bound to a wrapper
  that had **copied** the updater's values once at launch, so the popup's
  choice (written later by Sparkle into its standard defaults) was never shown
  and toggling did not reliably drive Sparkle. Fix: the "Updates" section now
  binds **directly to the shared `SPUUpdater`'s real properties**
  (`automaticallyChecksForUpdates`, `automaticallyDownloadsUpdates`) with live
  reads and write-through, and "Check for updates now" calls
  `updater.checkForUpdates()` on the shared updater. New tests: a mock-updater
  wiring test (write-through + persistence), a regression test that an external
  change (the popup) is visible immediately through the settings, and a
  source-level guard that the toggles bind to the shared updater directly.
  Full suite: **135 tests green**; `xcodebuild build`/`test` (Release) pass. The
  v1.1.0 zip asset was rebuilt, re-signed (signature verified with
  `sign_update`), and **replaced on the v1.1.0 release**; `appcast.xml` was
  regenerated with `generate_appcast`, re-committed, and re-uploaded to the
  release. Version remains 1.1.0 (build 2).
- Owner re-test steps for this fix:
  1. Install the replaced `MacOSTranslator-v1.1.0.zip` via README STEP 1.
  2. On first launch, answer Sparkle's popup with "automatically update and
     install"; then open Preferences → Updates: **both toggles must be ON**.
  3. Toggle "Check for updates automatically" OFF and "Install updates
     automatically" OFF → quit and relaunch → Preferences still shows both
     OFF (Sparkle's behavior really changed and persisted). Toggle them back ON.
  4. "Check for updates now" still triggers Sparkle's check (with 1.1.0 current,
     it reports the app is up to date).
- What was built:
- What was built:
  - **Sparkle 2 via Swift Package Manager:** the Xcode project now references
    `https://github.com/sparkle-project/Sparkle` (resolved to 2.11.0, stays on
    2.x) and links the `Sparkle` product into the app; `Sparkle.framework` is
    embedded in the built app (runpath `@executable_path/../Frameworks` added
    so the app finds it at launch — without it the binary crashed on start).
  - **Update feed:** `SUFeedURL` in the app's Info.plist points at the
    repo-hosted `appcast.xml` on the default branch
    (`https://raw.githubusercontent.com/reneschiller/MacOStranslator/main/appcast.xml`),
    a stable URL. Every release updates the committed `appcast.xml` and also
    attaches it to its GitHub Release. The feed is generated with Sparkle's
    `generate_appcast` tool during the release process; the v1.1.0 zip's
    `sparkle:edSignature` was verified against `sign_update` output.
  - **Update signing:** an EdDSA key pair was generated with Sparkle's
    `generate_keys`. The PUBLIC key is embedded in the app
    (`SUPublicEDKey` in `MacOSTranslator/Info.plist`). The PRIVATE key is
    stored ONLY outside the repo — in the owner's macOS Keychain ("Private key
    for signing Sparkle updates") plus a backup file at
    `~/.sparkle/MacOStranslator/sparkle_private_key.txt` (mode 600) — and is
    never committed (verified via git status). Losing it means updates can no
    longer be signed; README documents this for the owner.
  - **Preferences → Updates section:** "Check for updates automatically"
    (default on), "Install updates automatically" (default on), and
    "Check for updates now", bound to Sparkle's standard updater
    (`SPUStandardUpdaterController`, created in the AppDelegate at launch and
    kept alive). Sparkle shows its standard update dialog; Sparkle-installed
    updates arrive without the browser quarantine, so no Gatekeeper warning.
    The wiring sits behind a small `UpdateSettingsControlling` protocol
    (Sparkle-free, compiled into the test target too) so tests use a mock.
  - **App version 1.1.0:** `MARKETING_VERSION = 1.1.0`, `CURRENT_PROJECT_VERSION
    = 2`; the menu bar menu bottom line now reads "MacOSTranslator 1.1.0". The
    app target now uses a checked-in `MacOSTranslator/Info.plist`
    (`GENERATE_INFOPLIST_FILE = NO`, `INFOPLIST_FILE` set) because the
    generated-plist path did not pass through the custom `SUFeedURL` /
    `SUPublicEDKey` keys in this Xcode.
  - **Docs:** `CHANGELOG.md` 1.1.0 entry; README gained an "Automatic updates"
    section, update troubleshooting entries, an `appcast.xml` mention, and an
    owner-only section documenting where the private update key lives and why
    a backup must be kept.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  **133 tests green** (6 new M9 tests): feed URL shape (stable repo-hosted
  appcast), EdDSA public-key/signature validity (32-byte key, 64-byte
  signature), project wiring (Info.plist file used, SPM reference to the
  official Sparkle repo, SUFeedURL/SUPublicEDKey present and matching the code
  constants), the committed `appcast.xml` announcing version 1.1.0 with a valid
  edSignature and a `/releases/download/v1.1.0/` enclosure, update-settings
  defaults both on, and the mock-backed settings wiring (toggles write through,
  "check now" reaches the updater). The M8 bundle-version test now expects
  1.1.0. The built Release .app contains `Contents/Frameworks/Sparkle.framework`,
  `SUFeedURL`/`SUPublicEDKey`/`CFBundleShortVersionString = 1.1.0` in its
  Info.plist, launches and stays running (smoke-tested), and the release zip's
  signature was verified with `sign_update`.
- Known issues:
  - Real update download/install against the live feed is not covered by
    automated tests (accepted per SPEC.md section 10) — the owner checks it
    by hand with the `v1.1.0` release.
  - Sparkle-installed updates replace the app, so the Accessibility
    permission may need re-granting afterwards (README troubleshooting covers
    this); the same applies to Install-Update.command installs.
  - Ad-hoc signing and the first-run Gatekeeper/quarantine notes from M8 still
    apply to the first manual install.
- Owner should check next (using the `v1.1.0` release asset
  `MacOSTranslator-v1.1.0.zip`):
  1. Install via STEP 1 in README.md (Terminal + `Install-Update.command`) —
     the app must start and the menu bar menu bottom line must read
     **"MacOSTranslator 1.1.0"**.
  2. Menu bar icon → **Preferences…** → new **Updates** section with
     "Check for updates automatically" (on), "Install updates automatically"
     (on), and "Check for updates now". Click "Check for updates now" → since
     1.1.0 is the newest, Sparkle reports the app is up to date. Quit/relaunch
     → the toggles are remembered.
  3. On GitHub: release tagged **`v1.1.0`** with assets
     `MacOSTranslator-v1.1.0.zip` and `appcast.xml`; the committed
     `appcast.xml` on the main branch announces 1.1.0 with a signature; the
     Actions workflow ran green on the push; `CHANGELOG.md` has the 1.1.0
     entry.
  4. (Later) when a newer release exists, the app should find and install it
     automatically; if it does not, use the release zip's
     `Install-Update.command` as the manual fallback.

## Previous milestone: M8 — Release versioning & update convenience

- Status: done, pending owner acceptance.
- What was built:
  - **App version 1.0.0:** `MARKETING_VERSION = 1.0.0` (build number `CURRENT_PROJECT_VERSION = 1`) in the Xcode project, so the built app's Info.plist reads `CFBundleShortVersionString = 1.0.0`. The menu bar menu now shows a disabled line at its bottom, **"MacOSTranslator 1.0.0"** (read from the app bundle at runtime via the new `AppVersion` helper, so a future version bump only changes the project setting).
  - **Semantic release tags:** from this milestone on, releases are tagged `v1.0.0`, `v1.0.1`, `v1.1.0`, … and the tag always matches the app version. M8's release is tagged **`v1.0.0`** (the `m1`–`m7` tags remain as history).
  - **CHANGELOG.md** at the repo root with a "1.0.0" entry summarizing the completed milestones M1–M8.
  - **Install-Update.command** at the repo root, shipped inside every release zip. Double-clicking it: unpacks the accompanying app (if it is still zipped), removes the macOS quarantine attribute (`xattr -d com.apple.quarantine`) so the app opens without the Gatekeeper warning, quits a running old copy, replaces the app in `/Applications`, checks whether the Accessibility permission is still granted (prints exactly where to grant it if not), and launches the new version. It accepts `--no-launch` and an optional destination folder (used by the tests), and `--help`.
  - **README.md** rewritten in plain English, opening with the emphasized **STEP 1** install/update instructions (unzip → run `Install-Update.command` from Terminal — `bash ` + drag the file into the Terminal window + Return — never the app directly). It covers install/update, what the app is and its status, first launch (Accessibility permission, on-device model download), where things live (SPEC.md, PROGRESS.md, CHANGELOG.md, Releases), troubleshooting (security warning and that the script removes it, Accessibility lost after an update, app does not start, manual fallback), and the MAJOR.MINOR.PATCH versioning scheme.
  - **Release zip contents (from v1.0.0 on):** `MacOSTranslator.app` + `Install-Update.command` + `README.md`.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass — **127 tests green** (6 new M8 tests): the version menu-title formatting, the version read from the bundle Info.plist ("MacOSTranslator 1.0.0"), the script's existence, `--help` (exit 0 with usage), unknown option (exit 1), and a full scripted run against a dummy app in a temp folder proving quarantine removal and installation with `--no-launch` + custom destination. The Release .app's Info.plist shows `CFBundleShortVersionString = 1.0.0`, `CFBundleVersion = 1`.
- Known issues:
  - The version line in the menu bar menu is visual — check it by hand with the `v1.0.0` release build (bottom of the menu: "MacOSTranslator 1.0.0").
  - The real first double-click of `Install-Update.command` in Terminal is manual — the script logic itself is covered by the automated tests.
  - Owner-reported (M8 acceptance): Gatekeeper also warns about the **script itself** on its very first double-click, because the downloaded zip (and everything unpacked from it) carries the quarantine attribute — the script cannot remove its own flag before it runs. Owner follow-up: on current macOS the right-click dialog shows **no** "Open Anyway" button for scripts (only "Move to Trash"/"Done"). Reliable fix: open Terminal, type `bash `, drag `Install-Update.command` into the window, press Return — runs with no warning; afterwards `xattr -dr com.apple.quarantine .` in the unzipped folder so plain double-click works too. Owner follow-up 2: STEP 1 in README now runs the script **from Terminal first** (`bash ` + drag into Terminal + Return) instead of double-clicking; README Troubleshooting + this note updated; `v1.0.0` release asset re-uploaded with the updated README.
  - Same earlier notes still apply (ad-hoc signing, on-device model download on first translation, Accessibility may need re-granting after replacing the app — the script now reminds about this).
- Owner should check next (using the `v1.0.0` release asset `MacOSTranslator-v1.0.0.zip`):
  1. Download the `v1.0.0` release, unzip → you must see **three** items: `MacOSTranslator.app`, `Install-Update.command`, `README.md`.
  2. Run **`Install-Update.command` from Terminal** (STEP 1 in README: open Terminal, type `bash `, drag the script into the window, press Return — do NOT double-click the app). The install runs in the Terminal, ends with "Done"; the app in `/Applications` is replaced and launched, **without** the Gatekeeper warning. If Accessibility is missing, the Terminal prints where to grant it.
  3. Click the menu bar icon → at the very bottom of the menu: **"MacOSTranslator 1.0.0"** (greyed out).
  4. On GitHub: the release tagged **`v1.0.0`** exists with the zip attached, and its notes say what changed; `CHANGELOG.md` has the 1.0.0 entry; the Actions workflow ran green on the push.
  5. Update path: later, when a `v1.0.1` zip exists, run its `Install-Update.command` from Terminal the same way — the old app is replaced automatically.

## Previous milestone: M7 — Should-haves (always-on-top, history)

- Status: done; owner acceptance items fixed (see below), pending owner
  re-acceptance. (The recordable shortcut part was already built in M4; M7
  adds always-on-top and the history.)
- Owner acceptance fixes (all within M7):
  1. **Copy button placement, final:** the "Copy" button sits at the
     bottom-LEFT corner of the translation (right) pane — right of the split
     divider, under the translated text — matching the spec's UI layout
     (SPEC.md section 4). It is NOT in the bottom action bar. Behavior is
     unchanged (one click copies the translation, the button briefly shows
     "Copied", disabled while the result is empty).
  2. **Text box font size preference.** Preferences → Window now has a
     "Text box font size" picker (Small / Medium / Large, default Medium).
     It is persisted like the other preferences, applies live to both the
     source and the translation pane (including the placeholder), and
     "Reset to defaults" restores Medium. Medium equals the previous system
     text size (13 pt), so the default look is unchanged; Small is 12 pt,
     Large 16 pt. SPEC.md section 5 (Preferences table + reset row) updated
     in the same commit.
  3. **History button moved to the right pane's footer**, right beside the
     Copy button (bottom-left group of the translation pane). The left
     bottom bar now holds only Clear and Translate.
  4. **Clear button** in the left bottom bar, left of "Translate": empties
     the source box and clears the translation, detected language, and any
     error with it; cancels a pending auto-translate; disabled while the
     source is already empty.
  5. **App icon:** `AppIcon.png` (repo root, 1254×1254) is now the macOS app
     icon — generated `Assets.xcassets/AppIcon.appiconset` with all ten
     required sizes (16–1024 px) and wired it in via
     `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`. The built app embeds
     `AppIcon.icns` (verified in the Release .app) and the menu bar item now
     shows the icon (scaled to 18 pt, SF-symbol fallback if missing).
- What was built:
  - **Floating window (always on top):** a new "Floating window (always on
    top)" toggle in Preferences (Window section, default off, persisted).
    While on, the translator window is pinned above all other windows; the
    toggle applies live and is re-applied when the window is opened. "Reset
    to defaults" restores it to off (launch at login is still left unchanged;
    SPEC.md section 5 reset row updated to match).
  - **Translation history:** every successful translation (typed, debounced,
    or shortcut-triggered) is stored via SwiftData — the last 20, newest
    first, on disk inside the app only, no cloud. A new **History** button in
    the translator window opens a sheet listing the entries (languages +
    one-line previews); clicking an entry restores its text and languages and
    translates again without adding a duplicate entry; **Clear** deletes all.
    History survives app relaunches.
  - The history sits behind a small `HistoryStoring` protocol (real:
    `SwiftDataHistoryStore`, tests: in-memory mock), same pattern as the
    translation/clipboard/shortcut wrappers.
- How it works internally (for the record): new `HistoryStore.swift`
  (SwiftData `@Model` + store + shared on-disk container) and
  `HistoryView.swift` (history sheet). `Preferences` gained the persisted
  `alwaysOnTop` flag; the AppDelegate observes it and sets the translator
  window's level to `.floating`/`.normal`. `TranslatorViewModel` records each
  successful translation, exposes `historyEntries`, and offers
  `restoreFromHistory`/`clearHistory`. Notable fix found by the tests: the
  `ModelContainer` must be retained by the store — dropping it made inserts
  crash inside SwiftData (reproduced standalone, then fixed).
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  121 tests green (12 M7 tests + 5 font-size tests + 4 Clear-button tests):
  always-on-top default/persistence/reset, font size default/persistence/
  unknown-value fallback/reset and size ordering, Clear emptying
  source/translation/error, Clear on empty source, Clear cancelling a pending
  auto-translate, history newest-first ordering, the 20-entry cap, recording
  on manual and shortcut-triggered translations, no recording on failure or
  on history restore, startup loading, and the view-model list. The button
  moves and the icon are visual — check them by hand; the built Release .app
  contains `Contents/Resources/AppIcon.icns` and `CFBundleIconFile=AppIcon`.
- Known issues:
  - The real floating-window behavior and the history sheet layout are visual
    — check them by hand with the release build (`m7` asset).
  - Ad-hoc signing: right-click the app → Open → Open once per new build;
    re-grant Accessibility after replacing the app if needed.
  - Same M2–M6 notes still apply (on-device model download on first
    translation, launch-at-login registration ignored inside unit tests).
- Owner should check next (using the `m7` release asset):
  1. Download the `m7` release, unzip, right-click the app → Open → Open.
  2. Translate a few texts (type them or use double Cmd+C on selected text),
     then click **History** — now in the right pane's footer, beside **Copy**
     → newest first, with language labels and previews. Click an entry →
     the text is back in the left box and translated; the history must not
     grow. **Clear** in the history sheet empties it. Quit and relaunch →
     history still there (max 20).
  3. Preferences → **Floating window (always on top)** → on: the translator
     window stays above other windows; off: normal. Quit/relaunch → remembered.
  4. Preferences → **Text box font size**: switch Small → Medium → Large and
     watch both text boxes (and the placeholder) in the open translator window
     change size immediately. Quit/relaunch → the choice is remembered.
  5. In the translator window: the left bottom bar holds **Clear** (left of
     **Translate**, disabled when the source box is empty — clicking it wipes
     the source text, the translation, and any error); the right pane's
     bottom-left holds **Copy** then **History**. Copy still copies the
     translation and briefly shows "Copied".
  6. The app shows the new chat-bubble icon in Finder and in the menu bar
     next to the clock (relaunch the app after replacing it).
  7. Preferences → **Reset to defaults** → floating window off and font size
     Medium again; launch at login untouched. Quit/relaunch → still reset.
  8. Shortcut section still shows **Double ⌘C** and "Record…" still works
     (unchanged from M4).
  9. On GitHub, open the Actions tab and confirm the build+test workflow ran
     green on the push.

## Previous milestone: M6 — Polish

- Status: done; owner acceptance items fixed (three functional items plus four layout fixes, see below), pending owner re-acceptance.
- Owner acceptance layout fixes (all within M6, with screenshots):
  4. **Swap button stays centered.** The "Auto" button now occupies a fixed-width
     slot that is always reserved (it is simply invisible in auto-detect mode),
     and both sides of the top bar are equally flexible — so the ⇄ button stays
     visually centered between the dropdowns whether or not "Auto" is visible.
  5. **Bolder split line with spacing.** The divider between the two text panes
     is now an explicit 2 pt line with 8 pt of clear space on each side, so the
     text boxes no longer touch the divider.
  6. **Scrollbars only on overflow.** Both text panes are now backed by the same
     text-view component, which enables the vertical scrollbar only when the
     text is actually taller than the visible area (plus auto-hiding); there is
     no horizontal scrollbar at all.
  7. **Placeholder aligned with the caret.** The source box uses a fixed text
     inset of 8 pt on both axes and the placeholder is placed at exactly that
     offset, so "Type or paste text to translate…" sits precisely where typed
     text and the caret appear.
- Owner acceptance fixes (all within M6):
  1. **Auto-detect can be restored after a swap.** Swapping languages makes the
     source a fixed language (that is what a swap means), which used to leave no
     visible way back to auto-detect. There is now a small **"Auto" button**
     right next to the source dropdown whenever a fixed source is active; one
     click switches back to "Detect language". Auto-detect remains the default
     mode (new installs and Reset to defaults both start in auto-detect).
  2. **"Reset to defaults" button in Preferences.** Restores the
     owner-specified defaults: preferred target **English**, fallback **German**,
     source **auto-detect**, trigger **double Cmd+C** (launch at login is left
     unchanged). This changes the app's default target language from German to
     English, so SPEC.md sections 2, 5 and 9 were updated in the same commit to
     keep spec and repo in sync. The existing guard still applies: the fallback
     (German) differs from the preferred target (English).
  3. **Translator window UI fixes:** (a) the window title now shows
     "MacOSTranslator"; (b) the result pane no longer shows a pointless
     scrollbar when the text fits (scrollers auto-hide, no horizontal
     scrollbar); (c) the source box now looks like a proper text editor — a
     clearly visible rounded editable area with padding and a "Type or paste
     text to translate…" placeholder when empty, and the result pane got the
     same clean framed look; (d) the Preferences window is now resizable and
     scrolls when it is small instead of clipping its content.
- What was built (all the M6 polish items from SPEC.md section 9):
  - **Copy button** in the right pane's footer: one click puts the translation on
    the clipboard (the button briefly shows "Copied"). It is disabled while the
    result is empty. The clipboard write sits behind a small protocol, so the
    unit tests use a mock and never touch the real clipboard.
  - **Auto-selected result after a shortcut trigger:** when the global shortcut
    fills the window and translates, the result text is automatically selected
    (and focused), so pressing Cmd+C copies it right away — ready to paste
    elsewhere with Cmd+V. Manual typing/translating does not steal the
    selection while you work.
  - **Swap button (⇄)** between the two language dropdowns: exchanges source and
    target language DeepL-style — the old target becomes the source, the old
    source (or the detected language, or a sensible different language when
    the source is set to auto-detect) becomes the new target, and the current
    translation is moved into the source box and translated immediately into
    the new target.
  - **Window position memory:** the translator window remembers where you last
    placed it (and its size) and reopens there next time. A saved position that
    is no longer on any connected screen is ignored, so the window can never
    get lost off-screen.
  - **Character count** in the source pane's footer, next to the detected
    language (e.g. "Detected: English · 11 characters").
  - **Error states:** translation failures are mapped to clear, plain-language
    messages shown in red in the right pane — "language not supported on this
    device", "on-device model not downloaded yet" (with a note that the first
    translation in a new pair may offer the ~50–100 MB download), and generic
    failure text. Separately, when the **Accessibility permission is missing**,
    the window shows an orange hint banner explaining that the global shortcut
    needs it (manual translation still works); the hint appears and disappears
    live as the permission is granted or revoked.
- How it works internally (for the record): a new `ErrorState.swift` maps
  low-level errors to the user-facing states (`unsupportedLanguage`,
  `missingModel`, `missingPermission`, generic) — pure Foundation, fully unit
  tested. `WindowFrameStore.swift` persists the window frame in UserDefaults.
  The result pane is now a read-only, selectable `NSTextView` wrapper so the
  result can be selected programmatically after a trigger. The view model
  gained `copyTranslation()`, `swapLanguages()`, `characterCount`, a
  `selectResultSignal`, and a periodically re-checked `accessibilityGranted`
  flag (same 1.5 s cadence as the menu-bar permission poll). Clipboard writing
  is behind a `ClipboardWriting` protocol next to the existing M5 reader.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  100 tests green (the layout fixes are visual; the full suite still passes),
  including 23 new M6 tests: error-state mapping (unsupported
  language, missing model, missing permission, generic errors), the view model
  surfacing the mapped state and clearing it on the next success, the
  permission hint appearing/disappearing with the stubbed permission check,
  Copy writing the result to the (mock) clipboard and ignoring empty results,
  swap exchanging languages and retranslating the result (auto-detect, fixed
  source, and nothing-detected cases), the character count, the auto-select
  signal firing exactly on a successful shortcut-triggered translation (and
  not on failure), the window-frame store round-trip, persistence across
  instances, and rejection of invalid/corrupt data, plus the acceptance tests:
  reset-to-defaults restoring English target / German fallback / auto-detect /
  double Cmd+C (persisted across reload, launch-at-login untouched, fallback
  still != target), and restoring auto-detect after a swap (the engine then
  gets auto-detect again). Existing default-dependent tests were updated to the
  new owner-specified defaults.
- Known issues:
  - Real window positioning, text selection, and the real clipboard are not
    covered by automated tests (accepted per SPEC.md section 10) — check them
    by hand with the release build (`m6` asset).
  - Ad-hoc signing: right-click the app → Open → Open once per new build.
  - Same M2–M5 notes still apply (on-device model download on first
    translation, launch-at-login registration ignored inside unit tests,
    Accessibility permission may need re-granting after replacing the app).
- Owner should check next (using the replaced `m6` release asset):
  1. Download the `m6` release (asset replaced again with the layout fixes),
     unzip, right-click the app → Open → Open.
  2. Open the translator — the window title bar must read **"MacOSTranslator"**;
     type "Hello world" → the **English** translation appears by default now
     (new default target), and the left footer shows "Detected: English · 11
     characters". Check the layout: no scrollbar in either pane while the text
     fits (scrollbars must appear only for long text), the divider between the
     panes is a clearly visible line with space on both sides, and the
     placeholder "Type or paste text to translate…" lines up exactly with the
     text caret when you click into the empty source box.
  3. Click **Copy** in the right footer → the button shows "Copied" and
     Cmd+V in any other app pastes the translation.
  4. Click the **⇄ swap button** → the languages exchange and the translation
     moves into the left box and is translated back. When the **"Auto" button**
     appears next to the source dropdown, the ⇄ button must stay centered
     between the two dropdowns (compare with Auto hidden). Click "Auto" → the
     source is back on "Detect language" (auto-detect is still the default).
  5. Preferences… → **"Reset to defaults"** button → afterwards: preferred
     target English, fallback German, source Auto-detect, shortcut
     "Double ⌘C". Quit and relaunch → the reset values are still there. The
     fallback picker must still never offer the current target. The
     Preferences window must scroll when made small and resize freely.
  6. Move/resize the translator window, quit the app, relaunch → the window
     reopens at the same place and size.
  7. Select text in another app and press Cmd+C twice → the window appears
     with the translation **already selected** (press Cmd+C once to copy it).
  8. Remove the app from System Settings › Privacy & Security › Accessibility
     → an orange hint banner appears at the top of the translator window;
     manual translation still works. Re-grant → the banner disappears.
  9. Trigger a translation into a language pair whose model is not downloaded
     → the right pane shows the plain-language "model not downloaded yet"
     message instead of a raw error.
  10. On GitHub, open the Actions tab and confirm the build+test workflow ran
     green on the push.

## Previous milestone: M5 — Text capture on trigger

- Status: done, pending owner acceptance.
- What was built: the trigger now actually captures text. When you press the
  chord twice (default: Cmd+C twice) with text selected in any app, the app
  reads what your first press copied, puts it into the translator window's
  source box, detects the source language, and translates it immediately into
  your preferred target language from Preferences. If nothing was selected (or
  you are in a password field), the clipboard does not change — and then the
  trigger is **silently ignored**: no window appears, no message is shown. A
  single Cmd+C still copies normally and never opens the window.
- How it works internally (for the record): the keyboard monitor now also
  reports the chord's **first** press (which always passes through and performs
  your copy). At that moment the app notes the clipboard's change counter. When
  the second press fires the trigger, the app compares the counter: unchanged
  → nothing was copied → do nothing; changed → read the new clipboard text.
  The clipboard is wrapped behind a small protocol (`ClipboardCapturing`), so
  the unit tests use a mock pasteboard and never touch the real one. The
  captured text is handed to the translator window through a shared store
  (`TriggeredTextStore`), so it works even when the window has to be opened
  first; the window then fills its source box, resets its dropdowns to the
  stored preferences (auto-detect / preferred target), and translates at once.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  77 tests green, including 13 new M5 tests: clipboard change detection,
  "no change → no action", non-text/blank clipboard content ignored, the
  capture consuming a change so a later trigger without a new copy is ignored,
  the full trigger flow with and without a selection (monitor + detector +
  mocked pasteboard end to end), the first-press hook firing exactly for chord
  presses, and the view-model side (captured text lands in the source box and
  translates exactly once into the preferred target, session dropdowns are
  reset, fixed-source mode is honored, same-language fallback still applies,
  and the store delivers/consumes the text).
- Known issues:
  - Real keyboard interception and the real clipboard are not covered by
    automated tests (accepted per SPEC.md section 10) — the owner must test the
    actual double Cmd+C in another app using the **release build** (`m5`
    asset), not the Xcode debugger. After replacing the app, the Accessibility
    permission may need to be granted again in System Settings.
  - Ad-hoc signing: right-click the app → Open → Open once per new build.
  - The result is not auto-selected for Cmd+V yet, and there is no copy button
    yet — that is M6.
  - Same M2/M3/M4 notes still apply (on-device model download on first
    translation, launch-at-login registration ignored inside unit tests).
- Owner should check next (using the `m5` release asset):
  1. Download the `m5` release, unzip, right-click the app → Open → Open.
     Grant Accessibility again if needed (System Settings › Privacy & Security ›
     Accessibility) after replacing the app.
  2. In any app (e.g. Notes or Safari), select some text and press Cmd+C twice
     quickly: the first press copies as usual, the second is swallowed, and the
     translator window comes to the front with the selected text in the left
     box, the detected language under it, and the translation into your
     preferred target language (German by default) on the right.
  3. Press Cmd+C twice with **nothing selected** (or in a password field):
     nothing must happen — no window, no message.
  4. A single Cmd+C must still copy normally with no window appearing.
  5. With the translator window already open, change its target dropdown to
     e.g. Japanese, then trigger the shortcut on selected text: the window must
     reset to your preferred target (German) and translate into it.
  6. Double Cmd+X (if you recorded it as the chord) moves the selected text
     into the translator (cut-to-translate).
  7. On GitHub, open the Actions tab and confirm the build+test workflow ran
     green on the push.

## Previous milestone: M4 — Global shortcut

- Status: done; four owner-reported bugs from acceptance testing fixed (see
  "Owner-reported fixes" below), pending owner re-acceptance.
- Owner-reported fixes (all within M4):
  1. **A closed window no longer reappears.** When the app is activated (shortcut
     trigger, menu bar click), only windows that are already on screen are raised;
     a window the user closed stays closed. The shortcut trigger and
     "Open Translator" now open/raise **only the Translator window**, and
     "Preferences…" only the Preferences window.
  2. **The shortcut recorder now applies.** Cause: the recorder cleared its
     "recorded!" callback before calling it, so the new chord was silently dropped
     and the label stayed "Double ⌘C". Now the recorded chord is delivered exactly
     once, shown in Preferences, saved, used by the global monitor, and still
     there after restarting the app. The **Cmd+X cut warning still appears** before
     a destructive chord is saved.
  3. **Keyboard-layout bug fixed (German QWERTZ: Y stayed Y).** Chords are now
     stored and matched as the *character the key actually produces on the current
     keyboard layout* — the recorder reads the event's real character
     (`charactersIgnoringModifiers`), and the global keyboard hook translates the
     pressed key through the current keyboard layout before matching. Pressing
     Cmd+Y on QWERTZ now records and displays "⌘Y". Non-letter keys (e.g. function
     keys) fall back to a readable label like "Key 99".
  4. **Record-apply chain verified end-to-end.** New unit tests prove that after
     recording a new chord: the OLD chord no longer triggers, the NEW chord
     does, the change survives an app reload, and the trigger callback fires
     exactly once per double press — through the same preference-observation
     wiring the app uses (63 tests green in total).
- What was built: the app now watches the keyboard system-wide and reacts to a
  **double-press of a chord** (default: Cmd+C twice within 500 ms, like DeepL):
  - The **first press always goes through normally** (your usual copy/cut still
    works). Only the **second press within half a second is swallowed** and fires
    the trigger, which brings the translator window to the front. Filling the
    window with the selected text is M5.
  - The chord is **recordable** in Preferences… (new "Shortcut" section, "Record…"
    button; hold Cmd and press a key). It is stored as a preference and survives
    restarts. Recording a **cut-based chord (Cmd+X) shows a warning first**,
    because the first press then moves the selected text out of the other app.
  - **Accessibility permission flow:** on first launch (without permission) the app
    shows a plain-language explanation and a button that opens System Settings ›
    Privacy & Security › Accessibility. The menu bar menu shows an
    "Accessibility Access Needed — Enable…" item until permission is granted; the
    app keeps checking and starts the keyboard watch automatically once granted.
    Without the permission, manual mode keeps working and no shortcut fires.
- How it works internally (for the record): a `CGEventTap` feeds key presses into
  a small, unit-tested state machine (`DoublePressDetector`); the state machine
  decides pass-through vs. swallow-and-trigger. The event tap, the permission
  check and the recorder live behind thin wrappers so tests never touch the
  real system hooks.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  63 tests green. M4 coverage: first press passes through, second press
  inside/outside/at the edge of the 500 ms window, non-matching keys don't
  disturb the timing, state resets after a trigger, chord matching by character
  (plain C and Cmd+X do not match Cmd+C), layout-correct recording (QWERTZ
  Cmd+Y records "Y"; lowercase matches uppercase; special keys get fallback
  labels), chord defaults/persistence, the destructive-chord flag, the
  record-and-apply chain through the same sink the app uses (old chord inert,
  new chord triggers, survives reload, trigger callback fires once), and the
  built app launches and stays running.
- Known issues:
  - Real keyboard interception is not covered by automated tests (accepted per
    SPEC.md section 10) — the owner must test the actual double Cmd+C in another
    app using the **release build**, not the Xcode debugger (SPEC.md section 13:
    from M4 on this is mandatory, because Accessibility behaves differently under
    the debugger). After replacing the app, the Accessibility permission may need
    to be granted again in System Settings.
  - Ad-hoc signing: right-click the app → Open → Open once per new build.
  - The trigger only raised the translator window at the time; clipboard
    capture and auto-translation on trigger were added in M5 (see above).
  - Same M2/M3 notes still apply (on-device model download on first translation,
    launch-at-login registration ignored inside unit tests).
- Owner should check next (re-test after the two fixes, using the replaced `m4` asset):
  1. Download the `m4` release, unzip, right-click the app → Open → Open.
  2. **Closed window stays closed:** open Preferences…, close it with the red
     button, then trigger the shortcut (double Cmd+C on selected text) or click
     the menu bar icon → only the Translator window appears; Preferences must
     NOT reappear. If Preferences is already open, activating the app may raise
     it, but it must never be reopened after being closed.
  3. **Recorder applies:** Preferences… → Shortcut shows "Double ⌘C"; click
     "Record…", press e.g. Cmd+Shift+S → the label changes to "Double ⇧⌘S"
     immediately. Quit and relaunch the app → Preferences still shows ⇧⌘S and
     double ⇧⌘S triggers the translator, while double Cmd+C no longer does.
     Recording Cmd+X must still show the cut warning before saving.
  4. **German layout:** with a German QWERTZ layout active, click "Record…" and
     press Cmd+Y → the label must show "Double ⌘Y" (not ⌘Z), and double Cmd+Y
     must trigger the translator.
  2. On first launch, the explanation dialog about Accessibility access appears;
     click "Open System Settings" and add MacOSTranslator under
     Privacy & Security › Accessibility (you may need to remove and re-add it
     after replacing the app). The menu bar menu shows "Accessibility Access
     Needed — Enable…" until it is granted.
  3. In any app (e.g. Notes or Safari), select some text and press Cmd+C twice
     quickly: the first press copies as usual, the second is swallowed and the
     translator window comes to the front. A single Cmd+C must still copy
     normally with no window appearing.
  4. Pressing Cmd+C twice with **nothing selected** used to still raise the
     window at the time; M5 added clipboard-change detection so it is now
     silently ignored (re-test in the M5 section above).
  5. Preferences… → Shortcut section shows "Double ⌘C"; click "Record…", press
     e.g. Cmd+Shift+S, and the label updates and persists after quitting and
     relaunching the app. Recording Cmd+X must show the cut warning first.
  6. Without Accessibility permission (remove the app in System Settings), the
     menu shows the "Enable…" item, no shortcut fires, and manual translation
     still works.
  7. On GitHub, open the Actions tab and confirm the build+test workflow ran
     green on the push.

## Previous milestone: M3 — Preferences

- Status: done; six owner-reported items fixed plus three UI tweaks, pending owner re-acceptance.
- UI tweaks (latest owner request):
  - The fallback picker is labeled "Fallback target language" (SPEC.md section 5
    row label synced to match).
  - The Preferences window is a standard titled window, so it has the usual
    red/yellow/green traffic-light buttons including Close (no code change was
    needed — it was already a regular window, not a borderless panel).
  - The Preferences page shows the info line "Changes are saved automatically
    and apply immediately."
- Owner-reported items from acceptance testing, all fixed:
  0. **Fallback target language must differ from the preferred target.** The
     fallback picker in Preferences no longer offers the current target, and
     changing the target to the fallback auto-moves the fallback to another
     language (same guard pattern as fixed-source != target). The runtime
     fallback chain stays as a safety net. SPEC.md section 5 updated.
  1. **Fallback target language is now a preference.** Preferences has a new
     "Fallback target language" picker (default English, persisted like the others).
     When the source language equals the target, the app now uses: the
     configured fallback language if it differs from the source; else the
     preferred target if it differs; else the first other supported language.
     SPEC.md sections 5 and 9 updated to match.
  2. **Fixed source can no longer equal the target.** The fixed-source picker in
     Preferences does not offer the current target language, and changing the
     target to the fixed source auto-adjusts the fixed source. The
     auto-detect collision case is still covered by the fallback (unit-tested).
  3. **Activating the app raises all its windows.** When the app becomes
     active (menu bar icon click, Open Translator, Preferences…), both the
     Translator and Preferences windows are brought to the front; opening one
     window makes it the key window without leaving the other behind.
  4. "Preferences…" opens its window reliably (fixed earlier).
  5. Clicking the menu bar icon no longer demotes the translator window
     (fixed earlier).
  1. **"Preferences…" opened no window.** Cause: it used
     `NSApp.sendAction(showSettingsWindow:)`, which does not reliably reach a
     SwiftUI `Settings` scene from a menu bar app. Fix: Preferences is now a
     regular SwiftUI window (`Window(id: "preferences")`) opened via
     `openWindow(id: "preferences")` — the same mechanism that provably works
     for the translator window since M1.
  2. **Clicking the menu bar icon demoted the translator window.** Cause: the
     SwiftUI `MenuBarExtra` menu gives no hook for "menu is about to open", so
     nothing kept the app active while the menu was open. Fix: the menu bar
     icon and menu are now built with AppKit (`NSStatusItem` + `NSMenu`), and
     `menuWillOpen` calls `NSApp.activate(ignoringOtherApps: true)`, so the app
     stays active and its window stays in front while the menu is open. "Open
     Translator" still activates the app and brings the window to the front
     (M1 behavior unchanged).
- What was built: the menu bar menu now has a "Preferences…" item that opens a
  Settings window with three options: preferred target language (default
  German), source language mode ("Auto-detect" or "Fixed language" with its
  own language picker), and a "Launch at login" toggle. Every change is saved
  immediately (UserDefaults, the store AppStorage uses) and is still there
  after restarting the app. The translator window starts from these
  preferences and follows changes made in Preferences while it is open. The
  same-language fallback from M2 now uses the configured preferred target
  instead of a hardcoded German.
- Design note: the dropdowns inside the translator window are session-only —
  changing them does not overwrite the stored preference, because the stored
  "preferred target" is what the future global shortcut (M5) will translate
  into.
- Verification: `xcodebuild build` and `xcodebuild test` (Release) both pass —
  36 tests green, including M3 tests for preference defaults, persistence
  round-trip save/load, unknown-value fallback, window/preferences sync, the
  fallback-language chain, the fixed-source != target guard, and the new
  fallback != target guard (incl. persistence after reload).
- Known issues:
  - The launch-at-login toggle registers the app as a login item via Apple's
    ServiceManagement; inside unit tests that registration is not possible and
    is ignored (the stored toggle value still round-trips, which is tested).
  - Changing a preference updates an already-open translator window live; the
    window's own dropdown changes are intentionally not written back to the
    stored preferences.
  - Same M2 notes still apply (ad-hoc signing, Gatekeeper right-click → Open,
    first translation may download Apple's on-device model).
  - Not in M3 (later milestones): recordable trigger shortcut (M4/M7),
    always-on-top (M7), history (M7), swap/copy buttons (M6).
- Owner should check next (re-test after the fixes):
  1. Download the `m3` release (asset replaced with the fixed build), unzip,
     right-click the app → Open → Open.
  2. Menu bar icon → **Preferences… opens the settings window** — a normal
     window with the standard title bar and the red close button; the bottom of
     the page shows "Changes are saved automatically and apply immediately.".
     In the Translation section you now also see **"Fallback target language"** (default
     English). Switch preferred target to e.g. French, source language to
     "Fixed language" → Spanish, fallback to Japanese, and turn on
     "Launch at login".
  3. In Preferences with source mode "Fixed language": the fixed-source
     picker must **not offer the current target language** (e.g. French when
     the target is French). Also try setting the target to the fixed source
     language — the fixed source should change by itself. Likewise the
     **fallback picker must not offer the current target language**; setting
     the target to the fallback language should auto-move the fallback.
  4. Quit the app and relaunch it: Preferences… should still show French /
     Fixed Spanish / Japanese / launch at login on, and the translator window
     should open with French as the target and Spanish preselected as the source.
  5. Same-language fallback: with fallback Japanese, type English text while the
     target is English → it should translate into Japanese. Set fallback to
     English instead → English text with English target should go to the
     preferred target (French).
  6. With the translator window open, change the target in Preferences… to
     e.g. Italian — the open window's target dropdown should follow.
  7. **Window focus:** with both Translator and Preferences open, click the
     menu bar icon — both windows stay in front, none left behind. "Open
     Translator" raises the translator window as before.
  8. Check System Settings → General → Login Items: MacOSTranslator should be
     listed when the toggle is on.
  9. On GitHub, open the Actions tab and confirm the build+test workflow ran
     green on the push.

## Previous milestone: M2 — Manual translation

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
