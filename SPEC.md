# Offline Translator for macOS — Product Spec

Copy this document into your repository as `SPEC.md` (root folder). The coding agent works from this file; update it whenever the app changes.

## 1. Vision

A lightweight translator app for macOS that is **fully offline by default**. It uses Apple's built-in on-device translation (the same engine as the system's translation features), not an online service. It looks and feels like DeepL's desktop app: a two-pane window with a source and a target language box, plus a global shortcut that grabs any selected text from any app and translates it instantly. Optionally (issue #5), the user can configure their own AI provider with their own API key to see a clearly labeled third pane with an AI translation; without a configured key the app is fully offline and shows no AI UI anywhere.

**Why this app exists:** Apple ships no standalone Translate app on macOS (iOS/iPadOS only). On the Mac, system translation is only reachable through the right-click "Translate" context menu — which appears only in apps using standard system text views — and Safari's page translation. This app makes the same on-device translation available everywhere, in any app, via one shortcut, with a proper DeepL-style window. It uses the Translation framework directly, so it does not depend on the context menu being offered by the source app.

## 2. Core Requirements

**Must have**
1. Fully offline translation via Apple's Translation framework (on-device models) — this is the default and always-on path. The optional AI pane of issue #5 (own API key, third pane) is the only part that can send text to a user-configured online provider, and it exists only when a key is configured (see sections 4 and 5).
2. Global trigger: a **user-recordable double-press shortcut** (default: Cmd+C twice quickly, like DeepL) while text is selected in any app opens the translator, fills the source box with the selected text, detects the source language, and translates into the preferred target language from the settings.
3. Manual mode: user types text into the source box and translates it.
4. Source and target language selectable via dropdowns in the window; a swap button exchanges the languages.
5. Preferences: preferred target language (default: English), source language mode (auto-detect or fixed), and the trigger shortcut (default: double Cmd+C, user-recordable).
6. Result text can be copied to the clipboard and pasted elsewhere with one click.
7. Runs as a **menu bar app**: an icon next to the clock in the macOS menu bar, no Dock icon, no app window until invoked. The menu bar menu offers: Open Translator, Preferences, Launch at Login (toggle), Quit.

**Should have**
8. Target box auto-selects the translation so Cmd+V pastes it immediately.
9. History of recent translations (last 20, in-app only, no cloud).

**Out of scope for v1**
- No online translation services, no cloud sync, no iOS version, no document/file translation.

## 3. User Flows

### Flow A: Shortcut trigger (the DeepL-like flow)

```mermaid
flowchart TD
  A["User selects text in any app"] --> B["Presses the trigger chord twice within 500 ms"]
  B --> C["First press passes through, performs its normal action, copy or cut"]
  C --> D["Second press is swallowed and fires the trigger"]
  D --> E{"Did the clipboard change?"}
  E -- "Yes" --> F["Translator window comes to front, text lands in source box"]
  E -- "No, nothing selected or secure field" --> G["Silently ignore"]
  F --> H["Language detection identifies the source language"]
  H --> I["Instant translation into preferred target language"]
  I --> J["Target box shows result, preselected for Cmd+V"]
```

Notes:
- With the default chord (Cmd+C), the user's own first press copies the selection to the clipboard; the app only reads it. The clipboard keeps the copied text afterwards, like DeepL.
- The second press is swallowed, so it never performs a second action in the source app.
- If the recorded chord is destructive (Cmd+X), the first press **cuts** the text: it is moved out of the source document into the translator. This is intentional (cut-to-translate). The preference UI must warn about this before saving an X-based chord.
- If the clipboard did not change by the trigger (no selection, secure input field, app without copy support), the app does nothing and shows no message.

### Flow B: Manual use
1. User opens the app from the menu bar (or clicks its window).
2. Types or pastes text into the source box.
3. Source language is auto-detected (or set manually via dropdown).
4. App translates into the selected target language as the user types (debounced, ~0.5s after typing stops) or on Enter — and immediately when the target language changes (issue #11).
5. User copies the result or it is preselected for immediate Cmd+V.

## 4. UI Specification

Layout modeled on DeepL / Google Translate:

```
┌────────────────────────────────────────────────────────────────┐
│ [Source language ▾][Auto]       ⇄       [Target language ▾] [AI] │
│ ┌──────────────────┐  ┌──────────────────┐  ┌───────────────┐ │
│ │ Source text      │  │ offline transl-  │  │  Casual  [Copy]│ │
│ │                  │  │ ation       [Copy]│  │  …            │ │
│ │  (editable)      │  │ (read-only,      │  │  Professional │ │
│ │                  │  │  selectable)     │  │  …       [Copy]│ │
│ ├──────────────────┤  ├──────────────────┤  ├───────────────┤ │
│ │ detected: EN · N │  │ Mac OS Offline   │  │ Mistral · …  │ │
│ │ chars [Clear]    │  │ Translation      │  │ Sent to …    │ │
│ │ [History] [▶]    │  │                  │  │               │ │
│ └──────────────────┘  └──────────────────┘  └───────────────┘ │
└────────────────────────────────────────────────────────────────┘
```

- Each pane is a column with its own header row and its own footer line, all
  of one fixed height, so all headers, text boxes, and footers sit at exactly
  the same height: the source language dropdown (plus the "Auto" button)
  above the source box, the target language dropdown above the offline
  translation box, and — only when an AI provider is configured — the "AI"
  button at the right edge of that header.
- The panes are separated by equal fixed-width gaps; there are no divider
  lines between the text boxes. The swap button (⇄) sits centered above the
  gap between the source pane and the offline target pane.
- The header controls use fixed widths (the language dropdowns are wide
  enough that the full language name is always visible): opening the AI pane
  (which grows the window from ~700 pt to ~1050 pt) never resizes or moves the
  buttons — only the text boxes adjust to the window width.
- Each text box (including the AI pane) has an in-box title row of one fixed
  height at its top inside the box, so every box's content and placeholder
  starts at exactly the same height. The Apple boxes fill the row with a small
  title at the left, in the same formatting and position as the AI pane's
  section labels ("Casual"/"Professional"): the source box is titled
  "Source text", the offline box "offline translation" (with its Copy button
  at the right of the same row, keeping 8 pt of space to the right inner box
  frame, like the AI sections' copy buttons); the AI pane's row stays empty.
- Source pane: editable text editor with the Mac's built-in continuous spell
  checking (red underline for misspelled words, correction suggestions in the
  right-click menu, no automatic replacement unless the Autocorrection
  preference is on); the spell-check language follows the selected source
  language, or the system's automatic detection ("Automatic by Language") when
  the source is set to "Detect language". The translation pane has no spell
  checking.
- Source pane footer shows the detected language and character count, plus
  Clear, History, and Translate (in that order).
- Offline target pane: read-only but selectable text, selected automatically
  after a shortcut-triggered translation; while empty, the box shows a dark
  grey placeholder "Offline translation appears here" (aligned like the
  source box's placeholder); the Copy button sits inside the box at its
  top-right corner, in the same header row as the "offline translation"
  title (like the AI sections' copy buttons); underneath the box a line shows
  the description "Mac OS Offline Translation" (the same place where the AI
  pane shows its info line). Issue #10: when the source and target language
  are the SAME (fixed or auto-detected), the offline pane does not call the
  translation engine at all and nothing is recorded in the history; instead the
  empty box shows a calm grey info text — "Source and target language are the
  same — nothing to translate offline." (info, not an error, no red styling).
  The target language is never switched silently anymore.
  Issue #11: changing the target language (the window dropdown, or the
  preferred target language in Preferences while the window is open)
  re-translates the current source text immediately into the newly selected
  language — any pending debounced auto-translate is cancelled first, so
  quick successive changes end up in the last selected language. With an
  empty source box, changing the target does nothing (issue #1 behavior).
  If the new target equals the resolved source language, the issue-#10 info
  text is shown instead of translating (no engine call, no history entry).
  The swap button, Translate button, and auto-translate while typing are
  unchanged.
- Window: compact (~700×360 pt), always-on-top option, remembers position.
  Source and target language may be set to the SAME language in the dropdowns
  (issue #10); swapping two identical languages is a no-op.
  Issue #13: when the translator window is opened or raised via the menu bar
  (menu item "Open Translator", or clicking the menu bar icon), the source
  text box takes keyboard focus immediately — cursor visible, typing works
  without clicking into the field first. After using the window's controls
  (Translate, Clear, Copy, History, swap ⇄, the AI pane toggle, the
  preferred-language switch button (issue #14), or a language dropdown), focus
  returns to the source box — EXCEPT while translated text
  is selected in the result pane (auto-selected after the global shortcut
  trigger, or manually selected by the user): there focus stays on the result
  so Cmd+C/Cmd+V keep acting on the selected translation. Clicking into any
  pane still works as before; the Preferences window and all other windows
  are unchanged.
- Issue #10: when source == target and an AI provider is configured, the AI
  pane treats the input as an OPTIMIZATION request instead of a translation:
  it improves the text in that language (grammar, spelling, style, clarity,
  natural phrasing). Sentence mode still returns {"casual", "professional"}
  — now the polished casual and professional versions; word mode (1–2 words)
  still returns the alternatives array with usage notes — now wording options
  / synonyms in the same language (JSON parsing unchanged). The AI pane's
  header row shows the mode, e.g. "EN → EN · optimize".
- The language dropdowns list only languages supported by Apple's Translation framework, plus "Detect language" for the source side (which stays at the very top of the source dropdown). Issue #14: both dropdowns pin the two preferred target languages from Preferences at the top (first preferred, then second preferred), followed by a small divider, then all remaining supported languages in their normal order.
- Issue #14: a small switch button sits next to the target-language dropdown (the ⇄ swap button stays unchanged). Tapping it toggles the target language between the two preferred languages: current = first → second, current = second → first, current = neither → first. Because of issue #11 the switch re-translates the current source text immediately; if the new target equals the source language, the issue-#10 grey "nothing to translate" info shows — that IS the optimization mode, and the AI pane optimizes when configured. With an empty source box the switch only changes the selected language (no translation, issue #1 behavior). The window's initial target language remains the FIRST preferred language, and the global shortcut flow is unchanged.
- Optional third (AI) pane (issues #5–#8): when an AI provider is configured (an API key exists in the Keychain) and the pane is switched on, the window shows three equal panes and its default width grows from ~700 pt to ~1050 pt; it stays resizable and its position is still remembered. An "AI" button at the right edge of the target header shows/hides the pane and the choice is persisted (default: on; "Reset to defaults" leaves it unchanged). The third pane shows a loading indicator while waiting, then either two stacked labeled sections "Casual" and "Professional" (sentence mode) or a list of alternative translations (1–2 words), each rendered as one compact inline line "N. Translation — usage note" with its own copy button on the same row (issue #9); each entry selectable; on error it shows the service's plain-language message; with an empty source box it shows an "AI translation appears here" placeholder. Issue #12: word-mode answers are parsed tolerantly — the alternatives list may be a bare JSON array or wrapped in an object under a common key ("alternatives", "translations", "options", "words", "results", …), each entry's wording may sit under "translation"/"word"/"text"/"alternative" and the usage note under "usage"/"note"/"context"/"nuance"; unusable entries are skipped and only an answer with no usable alternative at all counts as an error. The chat-completions request also asks the provider for strict JSON via `response_format: {"type": "json_object"}` (Mistral, OpenAI, OpenRouter). The sentence-mode JSON contract {casual, professional} is unchanged. Real AI content starts at the very top of the box so the AI inline text aligns with the inline text of the other two boxes; only the empty placeholder sits below an empty in-box title row (same fixed height as the Apple boxes' title rows), so the placeholder aligns with the other boxes' placeholders. Underneath the box (so the box aligns with the other two panes) a small line shows the provider + selected model on the left and the privacy reminder "Sent to <provider> — not offline." on the right. The Apple panes are unchanged and never blocked by the AI pane. Without a stored API key no AI UI exists anywhere.

## 5. Preferences (Settings scene)

| Setting | Default | Notes |
| --- | --- | --- |
| Preferred target language | English | Used in Flow A and as the window's initial target. Issue #14: pinned at the top of the window's language dropdowns together with the second preferred language |
| Second preferred target language | German | Issue #14: pinned at the top of the window's language dropdowns next to the first preferred language; the small switch button next to the target dropdown toggles the target between the two. Must differ from the first preferred language — the Preferences UI prevents setting them equal (picking the same language moves the other one to a different language automatically, same validation style as the old fallback rule). Covered by "Reset to defaults" (restores English + German) |
| Source language mode | Auto-detect | Or a fixed language; the fixed source MAY equal the preferred target language (issue #10: same-language input shows "nothing to translate" offline and optimizes in the AI pane) |
| Reset to defaults | — | A "Reset to defaults" button in Preferences restores: preferred target languages English + German (issue #14), source auto-detect, trigger double Cmd+C, floating window off, font size medium, spell checking on, autocorrection off, AI provider Mistral with empty model (launch at login, the stored AI API key, and the AI pane show/hide toggle are left unchanged). The fallback target language preference was removed in issue #10 — a value stored by older versions is simply ignored |
| AI translation (optional, issues #6–#8 of #5) | Provider Mistral; no API key stored | Preferences → "AI translation" section: provider preset (Mistral / OpenAI / OpenRouter / Custom), base URL (prefilled by the preset, editable only for Custom), masked API key field with show/hide toggle, and a model picker fed by the provider's model list (GET <base URL>/models; free-text fallback with a clear error on failure). The API key is stored in the **macOS Keychain only** — never in UserDefaults, never logged — and a "Remove key" button deletes it. The section shows the privacy note: "When the AI pane is visible, the text you type is sent to the selected provider. The built-in Apple translation always stays fully offline on your Mac." The feature counts as configured only when a key exists in the Keychain; without a key no AI UI exists anywhere in the app. When configured, the translator window's "AI" toggle (issue #8, default on, persisted, not touched by Reset to defaults) shows a third pane with the AI translation next to the two Apple panes (see section 4) |
| Trigger shortcut | Double Cmd+C | Recordable double-press chord (e.g. double Cmd+C, double Cmd+X); two presses within 500 ms count as one trigger |
| Floating window (always on top) | Off | Pin the window above others |
| Text box font size | Medium | Small / Medium / Large picker; applied live to both the source and translation panes |
| Spell checking | On | Continuous spell checking in the source box via the system spell checker (red underline + right-click suggestions); language follows the selected source language, else automatic detection. Applied live; the translation box never spell-checks |
| Autocorrection | Off | Automatically replaces misspelled words while typing in the source box (like Notes); applied live |
| Launch at login | Off | Needed for shortcut to work anytime |
| Updates | Check for updates automatically: On | Preferences → Updates offers "Check for updates automatically" (default on) and "Check for updates now", plus the current and newest available version. An automatic check also runs a few seconds after **every app launch** (in addition to Sparkle's regular schedule). Whenever a check (launch, scheduled, or manual) detects a new version, a popup appears immediately (the app is brought to the front) asking "Install Update" or "Skip This Version"; when a newer version is pending, the section also shows an "Install update vX.Y.Z (build N)" button that triggers the install. There is **no auto-install**: the update is installed only via the user's click, and Sparkle's auto-download/auto-install stays permanently off (issues #4, #5) |

## 6. Technical Foundation

- **Language:** Swift 6, SwiftUI, AppKit interop where needed.
- **Minimum macOS:** 15.0 (Sequoia). The Translation framework's `TranslationSession` requires it. Deployment target: macOS 15.0.
- **Translation:** Apple's `Translation` framework. `TranslationSession.Configuration(source:target:)` with `source: nil` auto-detects the source language. `LanguageAvailability.status(for:to:)` checks whether a language pair is ready; if the on-device model is missing, the framework offers the system download sheet.
- **Language detection:** the Translation session's auto-detect, backed by `NaturalLanguage` (`NLLanguageRecognizer`) as fallback for display purposes.
- **Global shortcut:** `CGEventTap` (keyboard event tap) detects the double-press trigger system-wide: two presses of the recorded chord within a 500 ms window. The first press always passes through (the user's normal copy still works); the second is swallowed and fires the trigger. Requires the **Accessibility** permission.
- **Capturing selected text:** no simulated key events in v1. The user's own first chord press performs the copy (or cut); the app detects the new clipboard content via `NSPasteboard` change counts and reads it. If the change count did not move, nothing was selected and the trigger is silently ignored.
- **Clipboard:** `NSPasteboard` with change-count tracking; never log or store clipboard contents beyond the history feature.
- **App shape:** menu bar app: `LSUIElement = true` in Info.plist (no Dock icon, no main menu bar of its own) plus a status item next to the clock, built with SwiftUI `MenuBarExtra` (or `NSStatusItem` if the menu needs features `MenuBarExtra` lacks). SwiftUI `Window` + `Settings` scenes for the translator window and preferences.
- **Persistence:** `UserDefaults` / `AppStorage` for preferences; SwiftData for history (should-have).

## 7. Permissions & First Run

- On first launch, the app explains in plain language why it needs **Accessibility** (to detect the shortcut and copy the selection) and links to System Settings › Privacy & Security › Accessibility.
- If the permission is missing, manual mode still works; the shortcut shows a hint instead.
- First translation in a new language pair may trigger a system dialog to download the on-device language model (~50–100 MB per language). The app should check availability first and surface this clearly.

## 8. Known Constraints (accepted by design)

- Apple's on-device models support a fixed set of ~20 languages (e.g. German, English, French, Spanish, Italian, Dutch, Polish, Russian, Portuguese, Turkish, Arabic, Hindi, Indonesian, Japanese, Korean, Chinese, Thai, Ukrainian, Vietnamese). If a language is not on the list, the app shows a clear message instead of failing silently.
- Translation quality = Apple system quality, not DeepL quality. This is accepted in exchange for full offline operation.
- The trigger intercepts keyboard events system-wide; the first press always passes through (the user's normal copy still works), and only the second press within the 500 ms window is swallowed.

## 9. Development Phases

The **milestone phase (M1–M10) is complete**: the app is built, tested, and released (see CHANGELOG.md and the GitHub Releases). All ongoing work is organized as **GitHub Issues** — see section 16 ("Issue-based workflow") for the backlog rules, per-issue versioning, and the standard session prompt.

## 10. Testing Strategy

Testing is the owner's safety net: he cannot read code, so automated tests plus a manual checklist are how every task is verified.

- **Framework:** XCTest, built into Xcode. The agent runs `xcodebuild test` headless in every task; a GitHub Actions workflow (macOS runner) additionally runs build + tests on every push, so regressions surface even outside agent sessions.
- **Testable by design:** the three system-dependent parts — translation engine (`TranslationSession`), keyboard trigger (`CGEventTap`), clipboard capture — are each wrapped behind a small Swift protocol. The app uses the real implementations; tests use mocks. This is what makes the app automatically testable at all.
- **Unit tests per issue:** each issue adds tests for the behavior it changes (mocked translation service, preference persistence, double-press state machine, clipboard change detection, error-state mapping, …).
- **UI smoke test:** one automated UI test launches the app, opens the translator window from the menu bar icon, and types text into the source field.
- **Not automatically testable (accepted):** real keyboard events, the real Accessibility permission prompt, and real on-device translation models. These are covered by the issue's acceptance checklist, run by the owner after each release.
- **Visual feedback loop:** when the window looks wrong, the owner takes a screenshot and pastes it into the agent session as feedback. The agent reads images; this is the strongest quality loop for GUI work that automated tests cannot cover.
- **Definition of Done for every task:** `xcodebuild build` and `xcodebuild test` pass, the app launches, the owner has clicked through the changed behavior, and this spec is updated if behavior changed.

## 11. Acceptance Criteria (v1)

- [ ] Cmd+C twice on selected text in Safari/Notes/Mail translates it into the preferred target language within ~1 second (after models are downloaded).
- [ ] A single Cmd+C still copies normally; only the second press of a double is swallowed.
- [ ] Triggering with nothing selected (or in a secure field) is silently ignored, no window, no message.
- [ ] Double Cmd+X moves the text into the translator (cut-to-translate); the preferences warn before saving an X-based chord.
- [ ] Manual typing + translating works for all supported language pairs.
- [ ] App works fully offline after language models are downloaded (verify with Wi-Fi off).
- [ ] No crash if: no text selected on trigger, permission missing, language pair not downloaded, no internet for download dialog.
- [ ] The app never appears in the Dock; its icon sits in the menu bar next to the clock and all functions are reachable from its menu.
- [ ] `xcodebuild test` passes; unit tests cover language detection mapping, double-press timing logic, and clipboard change detection.

## 12. Working Rules for the Agent

- Always build with `xcodebuild` and run tests before declaring a task done.
- One issue per session; never change code outside the current issue.
- Every issue runs in a **fresh agent session**. The session starts by reading `SPEC.md`, `PROGRESS.md`, and the GitHub issue; the repo is the only memory, chats are disposable.
- Keep a `PROGRESS.md` in the repo root: current issue, status, known issues, what the owner should check next. Update it at the end of every issue.
- After each issue: update this spec if behavior changed, commit with a clear message, push to the GitHub repo.
- Explain every change in plain, non-technical language for review.

## 13. Builds, Releases & Owner Testing

- After every completed issue the agent builds the standalone app (`xcodebuild -configuration Release`), attaches it as a zip to a GitHub Release, and states in plain language what changed.
- **Release tags:** releases are tagged **semantically** (`v1.0.0`, `v1.0.1`, `v1.1.0`; PATCH for bugfixes, MINOR for features) and the GitHub tag must always match the app version (`MARKETING_VERSION`). Each version gets a `CHANGELOG.md` line. (The old `m1`–`m7` tags remain as history.)
- **Release zip contents:** every release zip contains the app, `Install-Update.command`, and `README.md`, and additionally publishes a **signed appcast** (`appcast.xml`) at a stable URL for Sparkle automatic updates.
- **Build numbers:** Sparkle only offers an update when the feed's version is newer than the installed one, comparing version first and then the build number (`CURRENT_PROJECT_VERSION`). Every release — including a re-release under the same version tag — must therefore use a **unique, increasing build number**, otherwise the update is not detected.
- **Iterations within one issue:** while an issue is being iterated (fix → owner feedback → fix), do NOT create a new version or a new tag. Keep the version unchanged, only increase `CURRENT_PROJECT_VERSION`, and replace the assets (zip + signed appcast) on the existing `v<version>` release. The version bump happens once, when the issue is accepted.
- The owner always tests the **standalone app** from the Release, never a debug build inside Xcode. Xcode is the agent's tool; the owner tests the product. This is mandatory since the global shortcut exists, because the Accessibility permission and keyboard event taps behave differently under the Xcode debugger.
- **Signing:** v1 is for personal use; ad-hoc signing is enough. macOS Gatekeeper blocks apps from unidentified developers on first launch: right-click the app > Open > Open (once per new build). If the app is ever distributed to others, signing + notarization via an Apple Developer membership (~$99/year) becomes a new issue.
- After replacing the app with a new build, the Accessibility permission may need to be granted again in System Settings › Privacy & Security › Accessibility.

## 14. Decisions

1. Shortcut trigger brings the **main app window** to the front (no floating popup).
2. Text-to-speech is **out of scope for v1**.
3. App name: **MacOS Translator** (matches the repo name `MacOStranslator`).
4. The trigger is a recordable double-press chord, default double Cmd+C, 500 ms window (DeepL-like).
5. If no text can be captured, the trigger is silently ignored.
6. Destructive chords (double Cmd+X) are allowed and cut the text into the translator; preferences warn before saving them.
7. The app is a **menu bar app**: icon next to the clock, no Dock icon.

## 15. Setup Steps for the Owner (non-technical)

1. Private repo: https://github.com/reneschiller/MacOStranslator (created).
2. `SPEC.md` committed in the repo (done). Keep this spec and the repo copy in sync: after every spec change here, update the repo file the same way (open it on GitHub, pencil icon "Edit this file", paste the current content, commit).
3. One-time: have the coding agent sign into GitHub when it first asks (it needs push access).
4. Work is organized as **GitHub Issues** (see section 16). For each issue, start a fresh agent session in the project folder with the standard prompt from section 16, and let it work.
5. Download the release for the issue, click through its acceptance checklist, give plain-language feedback (screenshots for anything visual), then close the issue.

## 16. Issue-based workflow

**Status:** the milestone phase is complete (M1–M10 done; the app is released with semantic versioning, Sparkle automatic updates with a signed appcast, CHANGELOG.md, README.md, and Install-Update.command). All ongoing work is now organized as **GitHub Issues** in this repo.

### Backlog rules

- Every improvement, extension, or bug becomes **one GitHub Issue** (English, plain language, understandable without programming knowledge).
- An issue states: **what** should change, **why**, and **acceptance criteria as a checklist** (what the owner will verify by hand).
- **Size rule:** one issue = one fresh agent session. If an issue is too large, split it into two issues before implementation.
- **Bug issues** are titled "Bug: ..." and include steps to reproduce plus expected vs. actual behavior.
- The **owner** creates and prioritizes issues; the agent never invents issues on its own.

### Versioning per issue

- Bugfix issue → **PATCH** bump (1.0.x); feature or improvement issue → **MINOR** bump (1.x.0); breaking changes only with an explicit owner decision → **MAJOR** bump. The version bump happens **once per accepted issue**.
- During iterations within one issue, keep the version and bump only the build number; replace the release assets under the existing tag (see section 13).
- App version (`MARKETING_VERSION`), GitHub release tag, appcast entry, and CHANGELOG line must always match.
- **Batching (owner option):** implementation stays one issue per session, but the owner may batch several completed issues into **one release**: a single version bump (MINOR for a feature batch, PATCH for a bugfix batch), one tag, one signed appcast, and one CHANGELOG block listing all issues of the batch.

### Standard prompt for every implementation session

```text
Read SPEC.md and PROGRESS.md, then read GitHub issue #N.
Implement exactly this issue and nothing else, following the
issue-based workflow in the spec: during iterations keep
the version and only bump the build number (the version is
bumped once per accepted issue, as appropriate), build with
xcodebuild and run the full test suite, refresh the signed
appcast for the release, commit and push until CI is green,
attach the release zip (app + Install-Update.command +
README.md) to the GitHub Release tagged v<version> (replacing
the assets on re-releases) with plain-language notes, add the
CHANGELOG.md line, update PROGRESS.md, and update SPEC.md if
the issue changes documented behavior. Explain every change
in plain, non-technical language. Never change anything
outside this issue. If anything is unclear or you are blocked,
stop and ask me instead of guessing. I am not a programmer.
```

### Owner acceptance

After each release the owner verifies the issue's acceptance criteria by hand on their Mac, then closes the issue. An issue is only done when its checklist is fully ticked and the release is accepted.