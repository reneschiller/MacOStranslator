# Offline Translator for macOS — Product Spec

Copy this document into your repository as `SPEC.md` (root folder). The coding agent works from this file; update it whenever the app changes.

## 1. Vision

A lightweight, fully offline translator app for macOS. It uses Apple's built-in on-device translation (the same engine as the system's translation features), not an online service. It looks and feels like DeepL's desktop app: a two-pane window with a source and a target language box, plus a global shortcut that grabs any selected text from any app and translates it instantly.

**Why this app exists:** Apple ships no standalone Translate app on macOS (iOS/iPadOS only). On the Mac, system translation is only reachable through the right-click "Translate" context menu — which appears only in apps using standard system text views — and Safari's page translation. This app makes the same on-device translation available everywhere, in any app, via one shortcut, with a proper DeepL-style window. It uses the Translation framework directly, so it does not depend on the context menu being offered by the source app.

## 2. Core Requirements

**Must have**
1. Fully offline translation via Apple's Translation framework (on-device models).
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
4. App translates into the selected target language as the user types (debounced, ~0.5s after typing stops) or on Enter.
5. User copies the result or it is preselected for immediate Cmd+V.

## 4. UI Specification

Layout modeled on DeepL / Google Translate:

```
┌──────────────────────────────────────────────────────┐
│  [ Source language ▾ ]      [⇄]      [ Target language ▾ ] │
│ ┌────────────────────────┬─────────────────────────┐ │
│ │                        │                         │ │
│ │  source text           │  translation            │ │
│ │  (editable)            │  (read-only, selectable)│ │
│ │                        │                         │ │
│ ├────────────────────────┼─────────────────────────┤ │
│ │ detected: EN           │ [Copy]                  │ │
│ └────────────────────────┴─────────────────────────┘ │
└──────────────────────────────────────────────────────┘
```

- Two equal panes side by side; a swap button (⇄) between the language dropdowns.
- Source pane: editable text editor; footer shows the detected language and character count.
- Target pane: read-only but selectable text; footer shows Copy button; text is selected automatically after a shortcut-triggered translation.
- Window: compact (~700×360 pt), always-on-top option, remembers position.
- The language dropdowns list only languages supported by Apple's Translation framework, plus "Detect language" for the source side.

## 5. Preferences (Settings scene)

| Setting | Default | Notes |
| --- | --- | --- |
| Preferred target language | English | Used in Flow A |
| Source language mode | Auto-detect | Or a fixed language; the fixed source cannot equal the preferred target (the Preferences UI prevents it) |
| Fallback target language | German | Used when the source language (detected or fixed) equals the target language; if it equals the source too, the preferred target is tried next, then the first other supported language. Must differ from the preferred target language (the Preferences UI enforces it) |
| Reset to defaults | — | A "Reset to defaults" button in Preferences restores: target English, fallback German, source auto-detect, trigger double Cmd+C, floating window off, font size medium (launch at login is left unchanged) |
| Trigger shortcut | Double Cmd+C | Recordable double-press chord (e.g. double Cmd+C, double Cmd+X); two presses within 500 ms count as one trigger |
| Floating window (always on top) | Off | Pin the window above others |
| Text box font size | Medium | Small / Medium / Large picker; applied live to both the source and translation panes |
| Launch at login | Off | Needed for shortcut to work anytime |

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

## 9. MVP Milestones (one agent task each)

Each milestone is one small, testable task for the agentic loop. Do not start the next before the current one is reviewed and running.

1. **M1 — Skeleton:** Xcode project named **MacOSTranslator** (SwiftUI, macOS 15), menu bar app with an empty two-pane window, test target, and a GitHub Actions workflow that runs build + tests on every push. Builds with `xcodebuild` and runs.
2. **M2 — Manual translation:** source/target text panes, language dropdowns (hardcoded supported list), TranslationSession integration, auto-detect source, translate button.
3. **M3 — Preferences:** Settings scene with target language, source mode, fallback language, launch at login; persisted via AppStorage. The fixed source language cannot be set equal to the preferred target language. Defaults: preferred target English, fallback German, source auto-detect, trigger double Cmd+C (kept in sync with the Preferences table in section 5).
4. **M4 — Global shortcut:** CGEventTap double-press detection with recordable chord (default double Cmd+C), 500 ms window, pass-through/swallow behavior, Accessibility permission flow with first-run explanation.
5. **M5 — Text capture:** read clipboard on trigger, detect clipboard change (silently ignore if unchanged), fill source box, translate automatically into preferred target.
6. **M6 — Polish:** copy button, auto-select result, swap button, window position memory, character count, error states (unsupported language, missing model, missing permission).
7. **M7 — Should-haves:** always-on-top option, history (SwiftData), recordable shortcut.
8. **M8 — Release versioning & update convenience:**
   - Set the app version to **1.0.0** (`MARKETING_VERSION` in the Xcode project) and a build number (`CURRENT_PROJECT_VERSION`). The menu bar menu shows the version at its bottom, e.g. "MacOSTranslator 1.0.0".
   - From now on releases are tagged **semantically**: `v1.0.0`, `v1.0.1`, `v1.1.0` (PATCH for bugfixes, MINOR for features). The GitHub tag must always match the app version. Create `CHANGELOG.md` at the repo root with a "1.0.0" entry summarizing the completed milestones. M8's release is tagged `v1.0.0` (the first official release; the `m1`–`m7` tags remain as history).
   - **Install-Update.command**: a double-clickable script shipped inside every release zip. On double-click it must: unpack the accompanying app, remove the macOS quarantine attribute (`xattr -d com.apple.quarantine`) so the app opens without the Gatekeeper security warning, replace the existing app in `/Applications`, check whether the Accessibility permission is still granted (print a clear hint where to grant it if not), and launch the new version.
   - **README.md** at the repo root, in English, understandable without programming knowledge, opening with the install/update instructions as a clearly emphasized first section (**STEP 1:** unzip the release and double-click "Install-Update.command" — do not double-click the app directly). It covers: step-by-step install and update via Install-Update.command; what the app is and its current status; first launch (Accessibility permission, language model download); where things live (SPEC.md, PROGRESS.md, CHANGELOG.md, Releases); troubleshooting (security warning and that the script removes it, Accessibility permission lost after an update, app does not start, manual fallback); and the versioning scheme (what MAJOR.MINOR.PATCH means).
   - Every release zip contains the app, Install-Update.command, and the README.md.
   - Verification: `xcodebuild build` and full test suite pass; script logic verified with tests where possible (argument handling, quarantine removal on a dummy file).
9. **M9 — Automatic updates via the Sparkle framework:**
   - Integrate **Sparkle 2** (the standard macOS update framework) via Swift Package Manager. Do NOT build a custom update downloader; use Sparkle for checking, downloading, and installing updates.
   - **Update feed:** every release gets an `appcast.xml` describing the new version, published at a stable URL reachable by the app (repo-hosted file or release attachment). The release process generates the appcast with Sparkle's generate_appcast tooling as part of creating a release.
   - **Update signing:** generate a Sparkle EdDSA update key pair. The PUBLIC key is embedded in the app (`SUPublicEDKey`). The PRIVATE key is stored ONLY outside the repository (e.g. the owner's macOS Keychain or a local file excluded via `.gitignore`) — it must NEVER be committed to the repo. The release process signs each update with it. The README documents for the owner where the private key lives and that a private backup copy must be kept; losing it means updates can no longer be signed.
   - Preferences get an **"Updates"** section using Sparkle's standard options: "Check for updates automatically" (default: on; Sparkle's default check interval), "Install updates automatically" (default: on), and a "Check for updates now" button. Sparkle shows its standard update dialog when an update is found.
   - Sparkle-installed updates arrive without browser quarantine, so they install without Gatekeeper warnings. Install-Update.command remains the documented path for first install and as manual fallback. Update the README's install section accordingly (automatic updates, what the owner must keep safe — the private update key — and troubleshooting incl. manual fallback).
   - Tests where the surface allows: preferences wiring to Sparkle, feed URL configuration, presence of the public key and correct Info.plist settings; the full existing suite stays green.
   - M9 is released as `v1.1.0` with a CHANGELOG.md line.
10. **M10 — Version display everywhere:** show the app version **including the build number** in all three places: (a) the menu bar menu's bottom line, e.g. "MacOSTranslator 1.1.0 (build 3)"; (b) the translator window's title bar, e.g. "MacOSTranslator 1.1.0 (build 3)"; (c) the Preferences → Updates section, which shows the **current version** (version + build) and the **newest available version** from the update feed when one is available. Tests cover the version-string formatting (version + build from the app bundle).

## 10. Testing Strategy

Testing is the owner's safety net: he cannot read code, so automated tests plus a manual checklist are how every task is verified.

- **Framework:** XCTest, built into Xcode. The agent runs `xcodebuild test` headless in every task; a GitHub Actions workflow (macOS runner) additionally runs build + tests on every push, so regressions surface even outside agent sessions.
- **Testable by design:** the three system-dependent parts — translation engine (`TranslationSession`), keyboard trigger (`CGEventTap`), clipboard capture — are each wrapped behind a small Swift protocol. The app uses the real implementations; tests use mocks. This is what makes the app automatically testable at all.
- **Unit tests per milestone:**
  - M2: supported-language list/filtering, mock translation service, auto-translate debounce timing
  - M3: preference defaults, persistence, round-trip save/load
  - M4: double-press state machine (presses inside/outside the 500 ms window; first passes through; second swallowed and triggers; chord matching)
  - M5: clipboard change detection, "no change → no action", capture pipeline with mocked pasteboard
  - M6: error-state mapping (unsupported language, missing model, missing permission)
- **UI smoke test:** one automated UI test launches the app, opens the translator window from the menu bar icon, and types text into the source field.
- **Not automatically testable (accepted):** real keyboard events, the real Accessibility permission prompt, and real on-device translation models. These are covered by the manual acceptance checklist below, run by the owner after each milestone.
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
- One milestone per task; never change code outside the current task.
- Every milestone runs in a **fresh agent session**. The session starts by reading `SPEC.md` and `PROGRESS.md`; the repo is the only memory, chats are disposable.
- Keep a `PROGRESS.md` in the repo root: current milestone, status, known issues, what the owner should check next. Update it at the end of every milestone.
- After each task: update this spec if behavior changed, commit with a clear message, push to the private GitHub repo.
- Explain every change in plain, non-technical language for review.

## 13. Builds, Releases & Owner Testing

- After every completed milestone the agent builds the standalone app (`xcodebuild -configuration Release`), attaches it as a zip to a GitHub Release, and states in plain language what changed.
- **Release tags:** the milestone tags `m1`–`m7` remain as history. From v1.0.0 on, releases are tagged **semantically** (`v1.0.0`, `v1.0.1`, `v1.1.0`; PATCH for bugfixes, MINOR for features) and the GitHub tag must always match the app version (`MARKETING_VERSION`). Each version gets a `CHANGELOG.md` line.
- **Release zip contents:** from v1.0.0 on, every release zip contains the app, `Install-Update.command`, and `README.md`. From M9 on, every release additionally publishes a **signed appcast** (`appcast.xml`) at a stable URL for Sparkle automatic updates.
- **Build numbers:** Sparkle only offers an update when the feed's version is newer than the installed one, comparing version first and then the build number (`CURRENT_PROJECT_VERSION`). Every release — including a re-release under the same version tag — must therefore use a **unique, increasing build number**, otherwise the update is not detected.
- The owner always tests the **standalone app** from the Release, never a debug build inside Xcode. Xcode is the agent's tool; the owner tests the product. From M4 (global shortcut) on this is mandatory, because the Accessibility permission and keyboard event taps behave differently under the Xcode debugger.
- **Signing:** v1 is for personal use; ad-hoc signing is enough. macOS Gatekeeper blocks apps from unidentified developers on first launch: right-click the app > Open > Open (once per new build). If the app is ever distributed to others, signing + notarization via an Apple Developer membership (~$99/year) becomes a new milestone.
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
4. Open a fresh agent session in an empty folder where the project should live on your Mac (e.g. `~/Developer`), paste the initial prompt below, and let it work.
5. Download the release for the milestone, click through its checklist items, give plain-language feedback (screenshots for anything visual).
6. From M2 on, always start a fresh session with the repeat prompt.

**Initial prompt (first session, milestone M1):**

```text
Clone the repo https://github.com/reneschiller/MacOStranslator into the
current folder (sign into GitHub when asked), then read SPEC.md at the repo
root. It is the complete product spec and the single source of truth for
this project. Then:

1. Create PROGRESS.md in the repo root: the milestone plan with M1 marked
   "in progress".
2. Implement milestone M1 only: an Xcode project named MacOSTranslator
   (SwiftUI, macOS 15 deployment target) for a menu bar app (LSUIElement,
   no Dock icon), with an empty two-pane translator window, a test target,
   and a GitHub Actions workflow that runs build + tests on every push.
3. Before you say you're done: build with xcodebuild and run the full test
   suite in Release configuration. Fix everything until green.
4. Explain every change in plain, non-technical language: what you did,
   what it means, and what I should check by hand.
5. Commit with a clear message, push, and attach the built app as a zip to
   a GitHub Release tagged m1, with plain-language release notes.
6. Update PROGRESS.md: M1 done pending owner acceptance, known issues,
   and what I should check next.

Rules: never change anything outside the current milestone. If the spec is
unclear or you are blocked, stop and ask me instead of guessing. Do not
start M2. I am not a programmer; keep all explanations non-technical.
```

**Repeat prompt (every session from M2 on):**

```text
Read SPEC.md and PROGRESS.md in this repo. Implement the next open
milestone only. Build with xcodebuild and run the tests before you say
you're done. Attach the built app as a zip to a GitHub Release tagged with
the milestone, update PROGRESS.md, and explain every change in plain,
non-technical language. Never change anything outside the current
milestone. If the spec is unclear or you are blocked, stop and ask me
instead of guessing. Do not start the next milestone.
```

## 16. Issue-based workflow (after the milestone phase)

**Status:** the milestone phase is complete (M1–M10 done; the app is released with semantic versioning, Sparkle automatic updates with a signed appcast, CHANGELOG.md, README.md, and Install-Update.command). All ongoing work is now organized as **GitHub Issues** in this repo.

### Backlog rules

- Every improvement, extension, or bug becomes **one GitHub Issue** (English, plain language, understandable without programming knowledge).
- An issue states: **what** should change, **why**, and **acceptance criteria as a checklist** (what the owner will verify by hand).
- **Size rule:** one issue = one fresh agent session. If an issue is too large, split it into two issues before implementation.
- **Bug issues** are titled "Bug: ..." and include steps to reproduce plus expected vs. actual behavior.
- The **owner** creates and prioritizes issues; the agent never invents issues on its own.

### Versioning per issue

- Bugfix issue → **PATCH** bump (1.0.x); feature or improvement issue → **MINOR** bump (1.x.0); breaking changes only with an explicit owner decision → **MAJOR** bump.
- App version (`MARKETING_VERSION`), GitHub release tag, appcast entry, and CHANGELOG line must always match.

### Standard prompt for every implementation session

```text
Read SPEC.md and PROGRESS.md, then read GitHub issue #N.
Implement exactly this issue and nothing else, following the
issue-based workflow in the spec: bump the version as
appropriate, build with xcodebuild and run the full test
suite, refresh the signed appcast for the release, commit and
push until CI is green, attach the release zip (app +
Install-Update.command + README.md) to the GitHub Release
tagged v<version> with plain-language notes, add the
CHANGELOG.md line, update PROGRESS.md, and update SPEC.md if
the issue changes documented behavior. Explain every change
in plain, non-technical language. Never change anything
outside this issue. If anything is unclear or you are blocked,
stop and ask me instead of guessing. I am not a programmer.
```

### Owner acceptance

After each release the owner verifies the issue's acceptance criteria by hand on their Mac, then closes the issue. An issue is only done when its checklist is fully ticked and the release is accepted.