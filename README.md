<p align="right"><a href="README.tr.md">🇹🇷 Türkçe</a> · 🇬🇧 English</p>

<p align="center"><img src="assets/icon.png" width="128" alt="Ada logo"></p>

<h1 align="center">Ada</h1>

<p align="center"><b>A small island that lives under your Mac's notch.</b><br>
Clipboard history · one-click AI questions · screenshots · folder shortcuts · tool notifications.<br>
Native Swift/SwiftUI · ~20–40 MB RAM idle · <b>everything stays on this Mac</b>.</p>

<p align="center"><a href="https://github.com/sinan44/ada/releases/latest"><b>⬇ Download (DMG)</b></a> · <a href="https://sinan44.github.io/ada/">Website</a></p>

<p align="center"><img src="docs/img/hero.gif" width="720" alt="Ada under the notch: hover to expand"></p>

## What it does

| | |
|---|---|
| 📋 **Clipboard history** | Text, images, links. Session and Permanent tabs, search, search inside images (Apple Vision, on-device), templates. Password-manager items are never stored. |
| ✨ **Ask** | Type or dictate a question, pick Claude · ChatGPT · Gemini, and it is pasted there. Sending always needs your click. |
| 📸 **Screenshots** | Double Ctrl → select an area → send it to an AI or turn it into text. A mini island follows. |
| ✂️ **Selected-text menu** | Double right Cmd → Ask Claude · Translate · Fix · Summarize. |
| 🔔 **AI notifications** | One `ada notify` command for Claude Code, OpenCode, Codex, Gemini CLI: done / waiting / needs permission. Allow / Deny from the island for Claude Code. |
| 📁 **Shortcuts** | Add any folder or file; Ada detects the source (Mac, iCloud, Google Drive, OneDrive, Dropbox, Box) and groups it with its real logo. |
| 🧰 **Accelerators** | Paste plain, quick note, convert (case, JSON, URL), text snippets (`;mail`). |
| 🪄 **Magic tool** | Shrink/resize/convert images; compress PDFs and Office documents, pick pages. Originals are never modified. |
| 📊 **Modules** | CPU/RAM, music, next meeting, pomodoro, file shelf, resource alerts. |

Every feature is optional and can be switched off in Settings. Five themes (Aurora, Sunset, Ocean, Forest, Classic). The interface follows your Mac's language (English or Turkish) and can be changed in Settings.

| Clipboard | Ask | Tools |
|:-:|:-:|:-:|
| <img src="docs/img/pano.png" width="250" alt="Clipboard history"> | <img src="docs/img/sor.png" width="250" alt="Ask"> | <img src="docs/img/araclar.png" width="250" alt="Tools"> |
| **Notifications** | **Magic tool** | |
| <img src="docs/img/bildirim.gif" width="250" alt="Notifications"> | <img src="docs/img/sihirli.png" width="250" alt="Magic tool"> | |

## Install
1. Download `Ada-1.0.1.dmg` from [Releases](https://github.com/sinan44/ada/releases/latest), open it, drag **Ada** to **Applications**.
2. macOS may warn that it "cannot verify Ada is free of malware". Ada is not signed with an Apple Developer ID or notarized, so this is expected. To open it: **right-click Ada → Open → Open**, or go to **System Settings › Privacy & Security** and click "Open Anyway". The source is open in this repo; you can build it yourself.
3. The setup wizard asks for permissions one by one (Accessibility, Screen Recording, Microphone, Speech Recognition). None is mandatory; a skipped permission only keeps its feature off. Reopen the wizard from Settings › General.

Requires macOS 14+ (tested on macOS 26).

## Connect AI tools
Notifications arrive over a local Unix socket (`~/Library/Application Support/Ada/ada.sock`); no port is opened.
- **Claude Code**: gear menu → "Set up Claude Code connection" (or `Ada.app/Contents/MacOS/Ada --install-hooks`). `~/.claude/settings.json` is backed up first and hooks are merged. Permission requests show up as Allow / Deny on the island; use "remove connection" to undo.
- **Other tools** (OpenCode, Codex, Gemini CLI…): run `Ada.app/Contents/MacOS/Ada notify --tool OpenCode --event done --message "finished"` from their hook/notify setting (events: `start`, `done`, `waiting`, `info`).
- **Chat apps** (ChatGPT, Gemini, DeepSeek, Grok, Claude): macOS does not allow reading message content; Ada only shows the logo of the open app and brings it forward on click.

## Build
No Xcode needed, Command Line Tools are enough: `./build.sh` (Ada.app), `./release.sh` (DMG). Icon: `tools/make-icon.sh assets/icon.png`.

## Privacy
Data stays local; OCR and dictation run on-device. Data goes to the internet only to the AI you pick, and only when you click. Items flagged by password managers are never stored. No auto-update, no analytics.

Developed by Mehmet Sinan Şenlik · License: MIT

Built with the help of Claude Code.
