<div align="center">

<img src="docs/media/hero.png" alt="NotchPilot" width="640">

# NotchPilot

### Your MacBook's notch, turned into a dynamic island for **Claude Code** & **Codex**.

Live token-usage rings, a now-playing glance, a drag-onto-the-notch file shelf,
a Claude Code session launcher, and AI-generated one-tap automations —
all in the space you were ignoring anyway.

<p>
  <img alt="platform" src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple">
  <img alt="arch" src="https://img.shields.io/badge/Apple%20Silicon-arm64-orange">
  <img alt="swift" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138?logo=swift&logoColor=white">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-blue">
</p>

[**⬇️ Download**](../../releases) · [Features](#-features) · [Install](#-install) · [How it works](#-how-it-works) · [Build from source](#-build-from-source)

</div>

---

> **Heads-up:** NotchPilot is an early **prototype**, shared as-is and free. It's a personal project I built for my own notch — now open-sourced for anyone who wants it or wants to learn from it.

## ✨ Features

NotchPilot sits on your notch as a slim, click-through pill. Hover or click it and it morphs open.

| | |
|---|---|
| **📊 Usage dashboard** | Live **Claude Code** + **OpenAI Codex** quota rings — 5-hour & weekly windows plus context fill — read straight from your local `~/.claude` / `~/.codex` files. No login, no API key, no telemetry. |
| **🎵 Now-playing glance** | The collapsed pill shows album art + a waveform when music is playing (via the system MediaRemote bridge). |
| **🗂️ File shelf** | Drag any file onto the notch and it's stashed in a tray you can grab from later. |
| **💬 Sessions** | A control center for your Claude Code sessions — launch, resume, or delete, each in a fresh terminal window, grouped by project. |
| **⚡ Automations** | Describe a task in plain language; NotchPilot uses your local `claude` CLI to generate a one-tap script button. Your subscription, no extra billing. |

<div align="center">

### Hover to expand
<img src="docs/media/demo-hover.gif" alt="hover to expand" width="520">

### Drag a file onto the notch
<img src="docs/media/demo-drop.gif" alt="drag file onto notch" width="520">

</div>

## 📥 Install

> **Requirements:** Apple Silicon (M1/M2/M3/…), **macOS 26 (Tahoe) or later**, and a MacBook with a notch.

1. Grab the latest **`NotchPilot-*.dmg`** from the [**Releases**](../../releases) page.
2. Open the DMG and **drag `NotchPilot.app` into `Applications`**.
3. **First launch — clear the Gatekeeper quarantine.** This is a personal build that is *ad-hoc signed and not notarized by Apple*, so macOS will block it the first time ("NotchPilot is damaged" / "unidentified developer"). One command fixes it for good:

   ```sh
   xattr -dr com.apple.quarantine /Applications/NotchPilot.app
   ```

4. Open NotchPilot from Applications. It runs in the menu bar (no Dock icon) — look at your notch.

<details>
<summary><b>Why the manual step?</b></summary>

A true zero-click install needs an Apple Developer ID signature + Apple notarization (a paid developer account). This free prototype skips that, so you strip the "downloaded from the internet" flag yourself. The command only removes that attribute — it doesn't modify the app. You can also [build it yourself](#-build-from-source) to avoid the step entirely.
</details>

## 🔒 Privacy

Everything is local. NotchPilot reads your Claude/Codex data files **on your machine only** — it does not upload usage, send analytics, or phone home. The single network call is the optional weather widget (approximate location via a public IP API). It is **unsandboxed** specifically so it can read your `~/.claude` and `~/.codex` dotfiles; the full source is right here for you to audit.

## 🛠 How it works

A native **SwiftUI + AppKit** menu-bar agent. A few of the interesting bits:

- **The notch overlay is a borderless `NSPanel`** pinned over the physical notch, kept on every Space via a private CoreGraphics Space. It's **click-through** except when fully open, so it never dead-zones your screen.
- **A second tiny "DropCatcher" window** sits over the notch to receive the opening click and file drags — because the main panel is click-through, it can't catch them itself.
- **Usage rings are read off disk, not the network**: Claude usage from `~/.claude/projects/**/*.jsonl` (deduped, cost-weighted) with real rate-limits when a status-line file is present; Codex from the newest `~/.codex/sessions/**/rollout-*.jsonl` `token_count` event.
- **Automations** call `claude -p` headless with *every tool disabled*, so the model can only emit a structured script (never touch your filesystem during generation), plus a save-time danger scan before any script becomes a button.

A full architecture tour lives in the source — start at `Sources/NotchPilot/App/AppDelegate.swift` and `Sources/NotchPilot/Window/`.

## 🧑‍💻 Build from source

```sh
git clone https://github.com/Jerrywang1109NTU/NotchPilot.git
cd NotchPilot
brew install xcodegen          # if you don't have it
./build.sh install             # generates the Xcode project, builds, installs to /Applications, launches
```

- `./build.sh` — build only · `./build.sh run` — build & run from the build dir · `./build.sh install` — build & install to `/Applications`
- `./make-dmg.sh` — produce a distributable `dist/NotchPilot-*.dmg`
- Build products go to `/tmp` on purpose (the project dir is iCloud-synced, and iCloud xattrs break `codesign`).

## 🙏 Credits

- [**mediaremote-adapter**](https://github.com/ungive/mediaremote-adapter) by ungive (BSD) — the now-playing bridge for modern macOS. Bundled under `Resources/MediaAdapter/`.
- [**NotchDrop**](https://github.com/Lakr233/NotchDrop) by Lakr233 — inspiration for the notch shape and the drag-onto-notch interaction.

## 📄 License

[MIT](LICENSE) © 2026 Jerry Wang. The bundled mediaremote-adapter is under its own BSD license (`Resources/MediaAdapter/LICENSE-mediaremote-adapter.txt`).
