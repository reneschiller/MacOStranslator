# Changelog

All notable changes to MacOSTranslator are documented here.
Versions follow semantic versioning (`MAJOR.MINOR.PATCH`): PATCH for bugfixes,
MINOR for new features, MAJOR for breaking changes. The GitHub release tag
always matches the app version (e.g. `v1.0.0`).

## [1.7.0] — 2026-12-28

### Added
- **Two preferred target languages with a one-click switch (issue #14,
  feature):** Preferences now offers a **Second preferred target language**
  (default German) next to the existing preferred target language (default
  English). The two must differ — if you pick the same language for both, the
  other one moves to a different language automatically (same validation
  style as the old fallback rule). Both preferred languages are pinned at the
  **top of the language dropdowns** in the translator window (source and
  target), followed by a small divider and then all remaining languages;
  "Detect language" stays at the very top of the source dropdown. A new small
  **switch button** next to the target-language dropdown toggles the target
  between the two preferred languages with one click (current = first →
  second, current = second → first, current = neither → first). The switch
  re-translates the current text immediately (issue #11 behavior); if the new
  target equals the source language, the calm grey "nothing to translate"
  info appears — that is the optimization mode, and the AI pane polishes the
  text when an API key is configured (issue #10). The global shortcut still
  translates into the FIRST preferred language, the window's initial target
  remains the first preferred language, and "Reset to defaults" restores
  English + German.
- **The source text box is focused automatically (issue #13, feature):** when
  the translator window is opened or raised via the menu bar (menu item
  "Open Translator", clicking the menu bar icon, or the global shortcut), the
  cursor is already in the source box — typing works immediately without
  clicking into the field first. After using the window's controls (Translate,
  Clear, Copy, History, ⇄ swap, the AI pane toggle, the new switch button, or
  a language dropdown), focus returns to the source box — except while
  translated text is selected in the result pane (auto-selected after the
  global shortcut, or manually selected): there focus stays on the result so
  Cmd+C/Cmd+V keep acting on the selected translation.

Released as 1.7.0 (build 23) — one batched MINOR release for issues #13 and
#14 — with a refreshed signed `appcast.xml` and release zip.

## [1.6.2] — 2026-12-22

### Fixed
- **A single word in the source box now shows AI word alternatives instead of a
  red error (issue #12, bug, PATCH bump):** previously, typing one word (e.g.
  "warum" with target English) could make the AI pane show the red error
  "The AI provider returned an answer that could not be understood. Please try
  again." even though the AI provider had answered fine — smaller models often
  wrap the requested list of alternatives in an extra object (e.g.
  `{"alternatives": [...]}`) or use slightly different key names, and the app
  only accepted one exact shape. Now the app understands all these variations:
  the alternatives list may be a bare array or wrapped in an object under a
  common key ("alternatives", "translations", "options", "words", "results",
  …), each entry's wording may be under "translation", "word", "text", or
  "alternative", and the usage note under "usage", "note", "context", or
  "nuance"; unusable entries are skipped, and only an answer with no usable
  alternative at all still shows the red error. In addition, the request now
  asks the provider for strict JSON (`response_format: {"type": "json_object"}`,
  supported by Mistral, OpenAI, and OpenRouter). Sentence mode is unchanged
  (still the casual/professional pair), and same-language word mode from 1.6.0
  (synonyms with usage notes) benefits automatically. Markdown code fences
  around the answer are still stripped, nothing is ever logged, and the app
  never crashes on a garbled answer. Released as 1.6.2 (build 22) with a
  refreshed signed `appcast.xml` and release zip.

## [1.6.1] — 2026-12-22

### Fixed
- **Changing the target language now re-translates the current source text
  (issue #11, bug, PATCH bump):** previously the offline (Apple) pane kept
  showing the old translation in the old target language until you typed
  again, pressed Translate, or used the swap button. Now, whenever the
  target language changes — in the window's dropdown or via the preferred
  target language in Preferences while the window is open — the text in the
  source box is translated again immediately into the newly selected
  language (any pending automatic translation is cancelled first, so quick
  changes always end up in the last selected language). With an empty
  source box nothing happens, and when the new target equals the source
  language the calm grey "nothing to translate" info text from 1.6.0 is shown
  instead of translating (no engine call, no history entry). The AI pane
  keeps refreshing on target-language change as before; the swap button,
  the Translate button, and auto-translate while typing are unchanged.
  Released as 1.6.1 (build 21) with a refreshed signed `appcast.xml` and
  release zip.

## [1.6.0] — 2026-12-21

### Changed
- **Same source and target language allowed (issue #10, feature, MINOR bump):**
  the source and target language may now be set to the same language in the
  window dropdowns and in Preferences. When they match (fixed or
  auto-detected), the offline (Apple) pane no longer silently switches the
  target and no longer calls the translation engine — it shows a calm grey
  info text, "Source and target language are the same — nothing to
  translate offline." (no error styling, no history entry; emptying the
  source still clears the pane immediately). With an AI key configured, the
  AI pane treats same-language input as an optimization request: sentences
  get polished "Casual"/"Professional" versions, 1–2 words get wording
  options with usage notes (synonyms in the same language), and the pane header
  shows the mode, e.g. "EN → EN · optimize". The "Fallback target language"
  preference was removed (a stored value from older versions is ignored).
  Swapping two identical languages is a no-op. Released as 1.6.0 (build 20)
  with a refreshed signed `appcast.xml` and release zip.

## [1.5.0] — 2026-12-20

### Changed
- **AI word-alternatives list shows the usage note inline (issue #9, enhancement,
  MINOR bump):** in the AI pane's word mode (source text of 1–2 words), each
  alternative is now rendered as one compact line — "1. Done — general" —
  with the number, the translation, and the usage note on the same line,
  instead of the usage note wasting a separate line below the entry. The
  per-entry Copy button is kept on the same row. Sentence mode (the stacked
  "Casual"/"Professional" sections) is unchanged. Released as 1.5.0 (build
  19) with a refreshed signed `appcast.xml` and release zip.

## [1.4.0] — 2026-12-20

### Changed
- **Offline translation box polish (owner request):** while the offline box is
  empty it now shows a dark grey placeholder "Offline translation appears
  here" inside the box (aligned like the source box's placeholder), and the
  **Copy button moved inside the offline box to its bottom-right corner**; the
  "Mac OS Offline Translation" caption stays in the line under the box.
  Released as a MINOR bump (1.4.0, build 15) with a refreshed signed
  `appcast.xml` and release zip.

### 1.4.0 (build 16) — 2026-12-20

### Changed
- **In-box titles and Copy placement (further owner feedback), released as a
  re-release under the same tag `v1.4.0` with the next unique build number
  (16) — version stays 1.4.0 per SPEC.md section 13; the release zip and
  signed `appcast.xml` were replaced and re-signed.**
- The offline translation box now looks like an AI section: a small title
  **"offline translation"** at the top-left inside the box (same formatting
  and position as "Casual" in the AI pane) and the **Copy button at the
  top-right inside the box**, like the AI sections' copy buttons.
- The source box got the same treatment: a small title **"Source text"** at
  the top-left inside the box.
- The "Mac OS Offline Translation" caption stays in the line under the
  offline box.

### 1.4.0 (build 17) — 2026-12-20

### Changed
- **Placeholder alignment + Copy spacing (more owner feedback), released as a
  re-release under the same tag `v1.4.0` with the next unique build number
  (17) — version stays 1.4.0 per SPEC.md section 13; the release zip and
  signed `appcast.xml` were replaced and re-signed.**
- All in-box title rows now share one fixed height, and the AI pane got an
  (empty) title row of the same height, so **"AI translation appears here"
  starts at exactly the same height** as the placeholders of the source and
  offline boxes.
- The offline box's **Copy button now keeps 8 pt of space to the right inner
  box frame**, like the copy buttons inside the AI pane.

### 1.4.0 (build 18) — 2026-12-20

### Changed
- **AI pane content alignment (more owner feedback), released as a re-release
  under the same tag `v1.4.0` with the next unique build number (18) — version
  stays 1.4.0 per SPEC.md section 13; the release zip and signed `appcast.xml`
  were replaced and re-signed.**
- Real AI content (the "Casual"/"Professional" sections, errors, the loading
  indicator) now starts at the very top of the AI box, so the **AI inline text
  aligns with the inline text of the source and offline boxes**. The empty
  placeholder "AI translation appears here" still sits below an empty title
  row, aligned with the other boxes' placeholders.

## [1.3.1] — 2026-12-20

### Fixed
- **Automatic update check now also runs shortly after every app launch
  (owner-reported):** previously the background check only ran on Sparkle's
  daily schedule, so a newly published version could go unnoticed until the
  next day even though the app had just been opened. Now a few seconds after
  the app opens, it checks for updates (when "Check for updates automatically"
  is on); if a new version is found, the install/skip popup appears right away.
  Released as a PATCH bump (1.3.1, build 14) with a refreshed signed
  `appcast.xml` and release zip.

## [1.3.0] — 2026-12-19

### Added
- **Optional AI translation next to the built-in offline Apple translation
  (issue #5, batched with its sub-issues #6–#8), released as one MINOR batch
  (1.3.0, build 11) per the batching rule in SPEC.md section 16.** The app
  stays fully offline by default: without a configured API key there is no
  AI UI anywhere. When you configure your own AI provider in
  Preferences → **AI translation** (issue #6: provider preset Mistral /
  OpenAI / OpenRouter / Custom, base URL, your own API key stored only in the
  Mac's Keychain with a show/hide toggle, and a model picker fed by the
  provider's model list), the translator window gains an **"AI" button** and a
  clearly labeled **third pane on the right** (issue #8): a small header with
  the provider and model, a loading indicator while waiting, and then either
  two stacked **"Casual"** and **"Professional"** sections (for a sentence)
  or a **list of alternative translations with usage notes** (for one or two
  words), each selectable with its own copy button. A line under the pane
  reads "Sent to <provider> — not offline." Behind the scenes (issue #7) a
  service layer sends the text about one second after you stop typing (an
  in-flight request is cancelled when the text changes) and shows clear
  plain-language errors for an invalid key, no internet, or a reached quota —
  the built-in Apple translation is never affected and always stays fully
  offline. The AI results are not added to the local history.
- SPEC.md (sections 1/2, offline promise) and README.md updated: offline by
  default; the AI provider is optional and clearly labeled.

### 1.3.0 (build 12) — 2026-12-19

### Changed
- **Translator window layout reworked (owner feedback on issue #5), released
  as a re-release under the same tag `v1.3.0` with the next unique build
  number (12) — the version stays 1.3.0 per SPEC.md section 13; the release
  zip and signed `appcast.xml` were replaced and re-signed.**
- Each pane is now a column with its own header row, so all headers, text
  boxes, and footers sit at exactly the same height: source language dropdown
  (plus "Auto") above the source box, target language dropdown above the
  offline translation box, and the "AI" button at the right edge of that
  header. The swap arrows (⇄) now sit directly above the divider line
  between the source and the offline target pane.
- The offline translation box now has its own description ("Mac OS Offline
  Translation") and a Copy button inside the box at the top-right — the same
  pattern as the AI pane's sections; the Copy button at the bottom window
  edge is gone (History stays in the offline pane's footer).
- The AI pane shows the provider + model line underneath the box (next to
  the "Sent to <provider> — not offline." line), so its text box aligns with
  the other two boxes.
- Header controls use fixed widths: opening the AI pane (window grows from
  ~700 to ~1050 pt) no longer resizes or shifts the buttons — only the text
  boxes adjust to the window width.

### 1.3.0 (build 13) — 2026-12-20

### Changed
- **Translator window fine-tuning (more owner feedback on issue #5), released
  as a re-release under the same tag `v1.3.0` with the next unique build
  number (13) — version stays 1.3.0 per SPEC.md section 13; the release zip
  and signed `appcast.xml` were replaced and re-signed.**
- The thin divider lines between the text boxes are removed; all panes are now
  separated by the same fixed gap, so the text boxes have equal distances to
  each other. The swap arrows (⇄) sit centered above the gap between the
  source and the offline translation box.
- The **History** button moved from the offline pane's footer into the source
  pane's footer, between **Clear** and **Translate**.
- The **"Mac OS Offline Translation"** label moved from inside the offline box
  to a line underneath the box — the same place where the AI pane shows
  provider + model and the privacy line; the Copy button sits at the right of
  that bottom line.
- The language dropdowns are wider (fixed 250 pt), so the full language name
  (e.g. "Detect language") is always visible.

## [1.0.0] — 2026-12-18

First official release. Summarizes the completed milestones M1–M8:

### Added
- Menu bar app (icon next to the clock, no Dock icon) with a two-pane
  translator window: editable source box on the left, read-only translation
  on the right (M1).
- Fully offline translation via Apple's on-device Translation framework:
  source/target language dropdowns with auto-detect, Translate button, and
  automatic translation ~0.5 s after typing stops (M2).
- Preferences: preferred target language (default English), source language
  mode (auto-detect or fixed), fallback target language (default German),
  launch at login, and "Reset to defaults" (M3, M6).
- Global shortcut: recordable double-press chord (default: double Cmd+C
  within 500 ms) that opens the translator on selected text in any app;
  the first press passes through, the second is swallowed; Accessibility
  permission flow with a first-run explanation (M4).
- Text capture: on trigger, the text your first press copied is read from
  the clipboard, placed in the source box, and translated into the preferred
  target language; silently ignored when nothing was selected (M5).
- Polish: Copy button, auto-selected result after a shortcut trigger, swap
  button (⇄), window position memory, character count, and clear
  error states (unsupported language, missing model, missing permission)
  (M6).
- Always-on-top ("floating window") toggle and a translation history (last
  20 entries, stored on device only) with a History button (M7).
- Release versioning: app version 1.0.0 shown at the bottom of the menu bar
  menu; semantic release tags (`v1.0.0` and up); this changelog;
  `Install-Update.command` in every release zip (unpacks the app, removes
  the quarantine attribute, installs to /Applications, checks the
  Accessibility permission, and launches the new version); and a
  non-technical `README.md` with install/update instructions (M8).

## [1.1.0] — 2026-12-18

### Added
- **Automatic updates via the Sparkle framework (M9).** The app now checks
  for new versions on its own and installs them: Preferences gained an
  **Updates** section with "Check for updates automatically" (on by
  default), "Install updates automatically" (on by default), and a
  "Check for updates now" button. Sparkle shows its standard update dialog
  when a new version is found; updates installed this way arrive without the
  browser download warning, so they install without Gatekeeper prompts.
- Every release publishes a **signed update feed (`appcast.xml`)** — both
  committed in the repo (stable URL the app reads) and attached to the
  GitHub Release. Updates are signed with an EdDSA key pair: the public key
  is embedded in the app, the private key is stored only outside the repo
  (the owner's macOS Keychain plus a local backup file) and is never
  committed.
- `Install-Update.command` remains the documented way to install the very
  first version and the manual fallback if automatic updates ever fail.

### 1.1.0 (build 3) — 2026-12-18

- **Version display everywhere (M10).** The app version including the build
  number — e.g. "MacOSTranslator 1.1.0 (build 3)" — is now shown in all three
  places: the bottom line of the menu bar menu, the translator window's title
  bar, and Preferences → Updates. The Updates section also shows the newest
  available version from the signed update feed when one is published.
- Released as a re-release under the same tag `v1.1.0` with the next unique
  build number (3); the release zip and `appcast.xml` were replaced and
  re-signed.

## [1.1.1] — 2026-12-18

### Fixed
- **Bug fix (issue #1):** when all text is removed from the source box
  (select all + delete), the translation box is now cleared immediately
  instead of still showing the previous translation. A pending automatic
  translation is cancelled when the source is emptied, and typing new text
  afterwards translates normally. Released as a PATCH bump (1.1.1,
  build 4) with a refreshed signed `appcast.xml` and release zip.

## [1.2.0] — 2026-12-19

### Added
- **Spell checking in the source box (issue #2), exactly like Notes, Mail,
  or Pages:** misspelled words are underlined in red while typing, and
  right-clicking an underlined word shows the Mac's correction suggestions
  in the context menu; picking one replaces the word. Nothing is ever
  replaced automatically by default. Uses the built-in macOS spell checker,
  so it works fully offline — no third-party component.
- The spell-check language follows the selected source language; with
  "Detect language" the Mac detects the language automatically
  ("Automatic by Language"). The translation (output) box is unchanged and
  never spell-checks.
- Preferences gained a **Text input** section with **Spell checking**
  (on by default) and **Autocorrection** (off by default; when on, behaves
  like in Notes). Both toggles apply to the source box immediately, without
  restarting the app, and are included in "Reset to defaults".
- Released as a MINOR bump (1.2.0, build 5) with a refreshed signed
  `appcast.xml` and release zip.

## [1.2.1] — 2026-12-19

### Fixed
- **Bug fix (issue #4):** automatic update *install* is removed. The app still
  checks for new versions automatically (and "Check for updates now" still
  works), but a found update is no longer downloaded and installed silently on
  quit — Sparkle's standard update dialog now informs you about the new
  version and the update is applied only when **you** click install there.
  Previously the auto-install quit the app but the old version relaunched, so
  the update never actually applied. Preferences → Updates no longer offers
  an "Install updates automatically" toggle; the auto-install option is
  permanently off inside the app, even if an earlier first-run popup choice
  had enabled it. Released as a PATCH bump (1.2.1, build 6) with a refreshed
  signed `appcast.xml` and release zip.

## [1.2.2] — 2026-12-19

### Fixed
- **Update prompt was invisible (owner-reported follow-up to issue #4):**
  when an update check — automatic or manual — finds a new version, a popup
  window now appears immediately (the app comes to the front) telling you the
  new version and asking **Install Update** or **Skip This Version**. Installing
  happens only through that popup or the new button — never silently.
  Previously Sparkle's own dialog was shown behind other windows for this menu
  bar app, so no prompt was ever noticed.
- **Install button in Preferences → Updates:** when a check has detected a
  newer version, the Updates section now shows an **"Install update vX.Y.Z
  (build N)"** button that triggers the installation directly.
- Released as a PATCH bump (1.2.2, build 7) with a refreshed signed
  `appcast.xml` and release zip.

### 1.2.2 (build 8) — 2026-12-19

### Added
- **AI provider settings in Preferences (issue #6, part of #5):** Preferences
  gained an **AI translation** section where you configure your own AI
  provider for the optional AI pane: a provider preset dropdown (Mistral,
  OpenAI, OpenRouter — which also provides Claude models — or Custom for any
  OpenAI-compatible address), a base URL field (prefilled by the preset,
  editable only for Custom), a masked **API key** field with a show/hide
  toggle, and a model picker that loads the provider's model list
  (free-text fallback with a clear error when the list cannot be loaded).
- The API key is stored in the **macOS Keychain only** — never in plain-text
  preferences, never logged, never committed — and a **"Remove key"** button
  deletes it. "Reset to defaults" resets provider/base URL/model but keeps
  the stored key. Without a stored key, no AI UI exists anywhere in the app.
- A plain-language privacy note in the section: "When the AI pane is visible,
  the text you type is sent to the selected provider. The built-in Apple
  translation always stays fully offline on your Mac."
- No version bump for this sub-issue (the batch bump to 1.3.0 happens once at
  parent issue #5); released as a re-release under the existing tag `v1.2.2`
  with the next unique build number (8) — the release zip and signed
  `appcast.xml` were replaced and re-signed.

### 1.2.2 (build 9) — 2026-12-19

### Added
- **AI service layer (issue #7, part of #5):** the internal service that talks
  to the configured AI provider is now in place. It picks one of two prompts
  based on the text — a single word or two words asks the AI for a list of
  alternative translations (each with a short usage note), anything longer
  asks for a casual and a professional version — and understands only the
  JSON answers it asked for (an unreadable answer shows a clear error instead
  of crashing). Requests are sent about one second after you stop typing, and
  an in-flight request is cancelled whenever the text changes. Clear
  plain-language errors are shown for an invalid API key, no internet
  connection, and a reached rate limit or quota. The API key is read only from
  the macOS Keychain and is never logged. The built-in Apple translation is
  completely unaffected by any AI error. Not user-visible yet — the AI pane
  itself arrives with parent issue #5.
- No version bump for this sub-issue (the batch bump to 1.3.0 happens once at
  parent issue #5); released as a re-release under the existing tag `v1.2.2`
  with the next unique build number (9) — the release zip and signed
  `appcast.xml` were replaced and re-signed.

### 1.2.2 (build 10) — 2026-12-19

### Added
- **Third AI pane in the translator window (issue #8, part of #5):** when an
  AI provider is configured in Preferences (an API key is stored in the
  Keychain) and the pane is switched on, the translator window shows a **third
  pane on the right** with the AI translation; the window grows from about
  700 to about 1050 pt wide and stays resizable, and its position is still
  remembered. An **"AI" button** in the top bar shows or hides the pane, and
  the choice is remembered across launches. The pane has a small header with
  the provider and the selected model, a loading indicator while the answer is
  on its way, and then either two stacked **"Casual"** and **"Professional"**
  sections (for a sentence) or a **list of alternative translations with usage
  notes** (for one or two words). Every part is selectable and has its own
  copy button. When the AI provider reports a problem, a clear plain-language
  message appears in the pane; with an empty source box the pane shows an
  "AI translation appears here" placeholder. A small line under the pane
  reminds you in plain language: "Sent to <provider> — not offline." The
  built-in Apple translation is completely unchanged and still updates
  instantly and fully offline, no matter what the AI pane does. Without a
  stored API key there is no AI UI anywhere in the app.
- No version bump for this sub-issue (the batch bump to 1.3.0 happens once at
  parent issue #5); released as a re-release under the existing tag `v1.2.2`
  with the next unique build number (10) — the release zip and signed
  `appcast.xml` were replaced and re-signed.
