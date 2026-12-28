# MacOSTranslator

A small translator app for your Mac. It lives in the menu bar (next to the
clock) and translates text **completely offline by default**, using the
translation engine that Apple already built into macOS — no internet service,
no account, nothing is sent anywhere. As an option (from version 1.3.0), you
can configure your own AI provider with your own API key to get a clearly
labeled third pane with an AI translation — see "Optional AI translation"
below. Without a configured key the app stays fully offline and shows no AI
features at all.

---

## STEP 1: Install or update (read this first!)

> **Do NOT double-click the app directly.** Instead:
>
> 1. Download the release zip from the [Releases](https://github.com/reneschiller/MacOStranslator/releases) page (e.g. `MacOSTranslator-v1.0.0.zip`).
> 2. Unzip it. You get three things: `MacOSTranslator.app`, `Install-Update.command`, and this `README.md`.
> 3. **Open Terminal first** (Applications → Utilities → Terminal), then run the installer from there: type `bash ` (with a trailing space), **drag `Install-Update.command` from the unzipped folder into the Terminal window** — its path appears automatically — and press **Return**.
> 4. Follow the messages in the Terminal window. When it says "Done", the new version is installed in `/Applications` and launched.
>
> **Why Terminal instead of a double-click on the script?** Files downloaded
> from the internet are marked as "quarantined" by macOS, and a double-click can
> be blocked with a security warning that offers no way around it. Running
> the script from Terminal (`bash …`) is not affected by this. Optionally,
> afterwards run `xattr -dr com.apple.quarantine .` in the unzipped folder once,
> so that plain double-clicking the script works from then on (see
> Troubleshooting below).

The script does everything for you: it unpacks the app, removes the
macOS security ("quarantine") flag so the app opens without a warning,
replaces any older version in `/Applications`, checks that the Accessibility
permission is still granted, and starts the new version.

**To update later:** from version 1.1.0 on you normally do not need this —
the app checks for new versions on its own and offers them to you (see
"Automatic updates" below). Keep using `Install-Update.command` for the very
first install and as a manual fallback whenever an update is not offered:
download the new release zip, unzip it, and run its
`Install-Update.command` from Terminal again — the same steps, it replaces
the old version automatically.

---

## Automatic updates (from version 1.1.0)

The app checks for new versions on its own and shows you a popup when one is
available — you install it with one click:

- Open **Preferences…** (menu bar icon → Preferences…) and look at the
  **Updates** section:
  - **Check for updates automatically** (on by default) — the app checks
    on a regular schedule **and also a few seconds after every app launch**,
    so a newly published version is noticed right away (from version 1.3.1).
  - **Check for updates now** — checks immediately.
  - **Install update …** — appears when a check has found a newer version;
    clicking it installs that update right away.
- Whenever a check (launch, automatic, or manual) finds a new version, a
  **popup window** appears (the app comes to the front) telling you the new
  version and asking **Install Update** or **Skip This Version** (from
  version 1.2.2).
  The update is installed **only when you click install** — the app never
  quits and installs silently by itself (from version 1.2.1).
- When an update is installed this way, it comes **without** the browser
  download warning, so it installs without any Gatekeeper prompt.
- The list of available versions is published as a signed file
  (`appcast.xml`) in this repository and attached to every GitHub Release.
  Only updates signed with the owner's private update key are accepted.

---

## What the app is and what it can do (current status)

- A menu bar app: an icon next to the clock, no Dock icon. Click it for
  **Open Translator**, **Preferences…**, **Launch at Login**, and **Quit**.
- A two-pane translator window: type or paste text on the left, the
  translation appears on the right. Source and target languages are chosen
  from dropdowns; a ⇄ button swaps them; the source language is detected
  automatically. Changing the target language dropdown re-translates the
  current text immediately into the new language (from 1.6.1). Source and
  target may also be set to the **same language** (from 1.6.0): the offline
  pane then calmly says there is nothing to translate, and the AI pane
  polishes your text in that language instead. From 1.7.0: your **two
  preferred target languages** (Preferences, defaults English + German) are
  pinned at the top of both dropdowns, and a small **switch button** next to
  the target dropdown toggles the target between them with one click — e.g.
  to jump between translating into another language and optimizing text in
  the same language. Also from 1.7.0: when the window opens, the cursor is
  already in the source box, so you can type right away.
- A global shortcut: select text in **any** app and press **Cmd+C twice
  quickly** (like DeepL). The translator opens with the text already
  translated into your preferred target language, ready to paste with Cmd+V.
  The shortcut is recordable in Preferences (default: double Cmd+C).
- Spell checking in the source box, just like in Notes or Mail: misspelled
  words get a red underline while typing, and right-clicking a word offers
  the Mac's correction suggestions (nothing is ever replaced on its own).
  Preferences → **Text input** has **Spell checking** (on by default) and
  **Autocorrection** (off by default, like in Notes when you turn it on); the
  spell-check language follows the selected source language and is detected
  automatically in "Detect language" mode. Both toggles apply immediately.
- Extras: Copy button inside the offline translation box (bottom-right; the
  empty box shows "Offline translation appears here"), translation history
  (last 20, stored only on your Mac), always-on-top window option, adjustable
  text size, and a window that remembers its position.
- **Optional AI translation (from 1.3.0):** if you configure your own AI
  provider in Preferences → **AI translation** (provider preset, your own
  API key stored only in the Mac's Keychain, and a model), the translator
  window gains an **"AI" button** and a clearly labeled **third pane** on the
  right with the AI translation — "Casual" and "Professional" for sentences,
  or a list of alternatives with usage notes for one or two words. A line under
  the pane says "Sent to <provider> — not offline." Without a stored API key
  there is no AI UI anywhere and the app is fully offline. If source and target
  language are the **same** (e.g. English → English, from 1.6.0), the AI pane
  does not translate but **improves** your text in that language — polished
  casual/professional versions for sentences, or wording options with usage
  notes for one or two words — and its header shows e.g. "EN → EN · optimize".
- Automatic updates: the app checks for new versions by itself and offers
  them in a dialog — you install with one click (Preferences → Updates), no
  download or script needed (from 1.1.0).
- Fully offline by default once the language models are on your Mac (see
  "First launch" below); the optional AI pane is the only part that can use the
  internet, and only when you configured a provider yourself.

## First launch

1. **Accessibility permission:** the global shortcut needs macOS
   "Accessibility" permission for the app. On first launch the app
   explains this and can open the right System Settings page for you:
   **System Settings › Privacy & Security › Accessibility → add
   MacOSTranslator.** Manual translation in the window works without it.
2. **Language model download:** the first time you translate into a new
   language pair, macOS may offer to download Apple's on-device language
   model (~50–100 MB per language). After that, translation works with
   Wi-Fi off.

## Where things live

- **This README** — how to install, update, and troubleshoot.
- **[Releases](https://github.com/reneschiller/MacOStranslator/releases)** — every version as a downloadable zip (app + Install-Update.command + README) plus the signed `appcast.xml` update feed.
- **[CHANGELOG.md](CHANGELOG.md)** — what changed in each version.
- **`appcast.xml`** — the signed update feed the app reads for automatic updates.
- **[SPEC.md](SPEC.md)** — the full product specification (what the app is
  supposed to do, milestone by milestone).
- **[PROGRESS.md](PROGRESS.md)** — which milestone is done, known issues, and
  what to check by hand.

## Troubleshooting

- **The "Install-Update.command" itself shows the malware/security warning:**
  the script was downloaded from the internet, so macOS marks it as
  "quarantined" — and a script cannot remove its own mark before it runs. On
  recent macOS versions the double-click/right-click dialog may not even offer
  an "Open Anyway" button for scripts. That is why **STEP 1 above runs the
  script from Terminal** (`bash ` + drag the file into the Terminal window +
  Return), which is not affected by the quarantine. Optionally, run
  `xattr -dr com.apple.quarantine .` in the unzipped folder once, so plain
  double-clicking the script works from then on. The script itself removes
  the flag from the app, so the app never shows the warning.
- **"MacOSTranslator is damaged and can't be opened" / security warning on
  first launch:** this is macOS Gatekeeper blocking apps from unidentified
  developers. `Install-Update.command` removes this block automatically
  (it runs `xattr -d com.apple.quarantine` on the app). If you started the app
  directly instead, double-click `Install-Update.command` and let it fix
  the app, or right-click the app → **Open** → **Open** once.
- **The shortcut (double Cmd+C) does nothing:** the Accessibility permission
  was probably lost — this happens when the app is replaced by an update.
  Re-add MacOSTranslator in **System Settings › Privacy & Security ›
  Accessibility**. `Install-Update.command` prints a reminder when it
  detects this.
- **The app does not start at all:** make sure you ran
  `Install-Update.command` (not just unzipped), and that the app is in
  `/Applications`. If needed, right-click the app → **Open** → **Open** once.
- **An update was found but will not install / the app says it is up to date
  but a newer release exists on GitHub:** use the manual fallback: download
  the new release zip, unzip it, and run its `Install-Update.command` from
  Terminal. Afterwards the app is on the new version and automatic updates work
  again.
- **After any update (automatic or via the script), the shortcut
  (double Cmd+C) does nothing:** replacing the app can drop its Accessibility
  permission. Re-add MacOSTranslator in **System Settings › Privacy &
  Security › Accessibility**.
- **Manual fallback:** if the script cannot run for some reason, you can do
  its steps by hand: unzip the release, drag `MacOSTranslator.app` into
  `/Applications` (replacing the old one), open Terminal in the unzipped
  folder and run `xattr -d com.apple.quarantine MacOSTranslator.app`, then
  double-click the app in `/Applications`.

## Versioning

Releases are tagged semantically: **`vMAJOR.MINOR.PATCH`** — for example
`v1.0.0`, `v1.0.1`, `v1.1.0`.

- **PATCH** (last number): bugfixes only, e.g. `1.0.0` → `1.0.1`.
- **MINOR** (middle number): new features, e.g. `1.0.1` → `1.1.0`.
- **MAJOR** (first number): big, breaking changes.

The tag on GitHub always matches the version shown at the bottom of the
app's menu bar menu (e.g. "MacOSTranslator 1.1.0"), and every version gets a
line in [CHANGELOG.md](CHANGELOG.md).

---

## For the owner: the update signing key (keep this safe)

Automatic updates are only accepted because each release is **signed** with a
private key that lives **only on your Mac — never in this repository**:

- In your **macOS Keychain** (login keychain), as the item
  "Private key for signing Sparkle updates".
- As a backup copy in the file
  `~/.sparkle/MacOStranslator/sparkle_private_key.txt` (readable only by
  your user account). Keep another copy somewhere safe off this Mac too.

The matching **public** key is embedded in the app (`SUPublicEDKey` in
`MacOSTranslator/Info.plist`). Never commit the private key to the repo. If
the private key is ever lost, new releases can no longer be signed and
automatic updates stop working — in that case a new key pair must be
generated and embedded in the next release, and `appcast.xml` must be signed
with the new key.
