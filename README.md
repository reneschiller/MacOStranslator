# MacOSTranslator

A small translator app for your Mac. It lives in the menu bar (next to the
clock) and translates text **completely offline**, using the translation
engine that Apple already built into macOS — no internet service, no account,
nothing is sent anywhere.

---

## STEP 1: Install or update (read this first!)

> **Do NOT double-click the app directly.** Instead:
>
> 1. Download the release zip from the [Releases](https://github.com/reneschiller/MacOStranslator/releases) page (e.g. `MacOSTranslator-v1.0.0.zip`).
> 2. Unzip it. You get three things: `MacOSTranslator.app`, `Install-Update.command`, and this `README.md`.
> 3. **Double-click `Install-Update.command`** (macOS opens it in Terminal).
> 4. Follow the messages in the Terminal window. When it says "Done", the new version is installed in `/Applications` and launched.
>
> **Note:** on the very first run, macOS may show its security warning for the
> script itself. The reliable fix is Terminal: type `bash `, drag
> `Install-Update.command` into the Terminal window, press Return (details
> in Troubleshooting below). From then on the script opens normally.

The script does everything for you: it unpacks the app, removes the
macOS security ("quarantine") flag so the app opens without a warning,
replaces any older version in `/Applications`, checks that the Accessibility
permission is still granted, and starts the new version.

**To update later:** download the new release zip, unzip it, and double-click
its `Install-Update.command` again — the same steps, it replaces the old
version automatically.

---

## What the app is and what it can do (current status)

- A menu bar app: an icon next to the clock, no Dock icon. Click it for
  **Open Translator**, **Preferences…**, **Launch at Login**, and **Quit**.
- A two-pane translator window: type or paste text on the left, the
  translation appears on the right. Source and target languages are chosen
  from dropdowns; a ⇄ button swaps them; the source language is detected
  automatically.
- A global shortcut: select text in **any** app and press **Cmd+C twice
  quickly** (like DeepL). The translator opens with the text already
  translated into your preferred target language, ready to paste with Cmd+V.
  The shortcut is recordable in Preferences (default: double Cmd+C).
- Extras: Copy button, translation history (last 20, stored only on your
  Mac), always-on-top window option, adjustable text size, and a window
  that remembers its position.
- Fully offline once the language models are on your Mac (see "First launch"
  below).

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
- **[Releases](https://github.com/reneschiller/MacOStranslator/releases)** — every version as a downloadable zip (app + Install-Update.command + README).
- **[CHANGELOG.md](CHANGELOG.md)** — what changed in each version.
- **[SPEC.md](SPEC.md)** — the full product specification (what the app is
  supposed to do, milestone by milestone).
- **[PROGRESS.md](PROGRESS.md)** — which milestone is done, known issues, and
  what to check by hand.

## Troubleshooting

- **The "Install-Update.command" itself shows the malware/security warning on
  the very first run:** the script was downloaded from the internet, so macOS
  marks it as quarantined — and a script cannot remove its own mark before it
  runs. On recent macOS versions the right-click dialog may not even offer an
  "Open Anyway" button for scripts. The reliable way is Terminal:
  1. Open Terminal (Applications → Utilities → Terminal).
  2. Type `bash ` (with a trailing space), then **drag `Install-Update.command`
     from the unzipped folder into the Terminal window** — its path appears
     automatically — and press Return. The script runs immediately, no warning.
  3. So that plain double-clicking works from then on, afterwards run once in
     the unzipped folder: `xattr -dr com.apple.quarantine .`
  (Right-click → Open → "Open Anyway" also works on macOS versions that offer
  the button.) The script itself removes the flag from the app, so the app
  never shows the warning.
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
app's menu bar menu (e.g. "MacOSTranslator 1.0.0"), and every version gets a
line in [CHANGELOG.md](CHANGELOG.md).
