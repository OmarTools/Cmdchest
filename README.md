<p align="center">
  <img src="assets/cmdchest.png" alt="Cmdchest logo" width="160" height="160">
</p>

<h1 align="center">Cmdchest</h1>

<p align="center"><strong>One click. 297 Windows tools. 12 languages.</strong><br>
A native Windows toolbox that repairs, cleans, secures and tunes your PC — no installs, no telemetry, no guesswork.</p>

<p align="center">
  <a href="README.ar.md">العربية</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.zh.md">简体中文</a> ·
  <a href="README.hi.md">हिन्दी</a> ·
  <a href="README.pt.md">Português</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?style=flat-square">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-PowerShell%20%2B%20WPF-2B59E0?style=flat-square">
  <img alt="Tools" src="https://img.shields.io/badge/tools-297-16A394?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-12-7B5CE0?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A9D6B?style=flat-square">
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Cmdchest main window: category list on the left, tool cards in the center, and the live output console at the bottom" width="860">
</p>

---

## What is Cmdchest?

Cmdchest is a single Windows desktop app that puts **297 carefully chosen maintenance tools** in one clean, searchable window. Instead of hunting through Control Panel pages, registry paths and long commands found on random forums, you pick a card, press **Run**, and watch the result live.

Every tool is written as a real, transparent command. You can read it on the card, copy it, or export it as a `.bat` file. Nothing is hidden.

## Why it stands out

- **297 tools across 18 categories** — repair, disks, network, cleanup, security, debloat, tweaks, apps, files, backups, productivity, power and more.
- **Built-in safety model** — every tool is labelled Safe, Caution or Risky. Risky tools ask for confirmation, show notes, and often provide an undo tool. Optional restore points protect before changes.
- **Real admin handling** — Cmdchest requests administrator rights when it starts, and falls back to a clear read-only mode with a one-click restart button if you decline.
- **Live output console** — long-running tools stream their output in real time, with elapsed timer, progress bar, stop button, copy, clear and log export.
- **Favorites and custom commands** — pin the tools you use, add your own commands, and export your favorites as a portable `.bat` menu.
- **12 languages, full right-to-left support** — English, Arabic, Spanish, French, German, Chinese, Hindi, Portuguese, Russian, Japanese, Indonesian and Turkish.
- **Zero dependencies, zero telemetry** — one small executable, offline by design, nothing phones home.
- **Community tweaks, clearly marked** — optional third-party tweaks are labelled with their source and can be hidden completely.

## Feature tour

| Category | What it gives you |
| --- | --- |
| Quick fixes | The most common Windows problems, one click away |
| Windows repair | DISM, SFC, restore points, printers, audio, boot config |
| Disks and storage | Drive health, error scans, TRIM/defrag, space analysis |
| Network and internet | DNS, Winsock, proxy reset, ping, trace route, Wi-Fi passwords |
| Cleanup and speed | Temp files, startup apps, memory/CPU hogs, power plans |
| Security and privacy | Defender, firewall, BitLocker, ports, accounts, hosts blocking |
| Debloat and privacy | Remove preinstalled apps, disable telemetry, ads, Recall, Copilot |
| Windows tweaks | Explorer, taskbar, performance tweaks — each with undo |
| System info and health | Hardware summary, battery/energy reports, reliability logs |
| Apps (winget) | Update, search, install and export your app list |
| Files and folders | Sort, archive, dedupe, bulk rename, zip, scheduled backups |
| Windows tools & settings | Direct shortcuts to every admin console and settings page |
| Productivity & power | Notes, timers, workspace launcher, shutdown, sleep, lock |

## Get started

1. Download **`Cmdchest.exe`** from this repository.
2. Double-click it and accept the administrator prompt.
3. Find a tool, press **Run**, and read the live output.

Windows SmartScreen may warn about a new, unsigned executable. Choose **More info → Run anyway**.

Prefer the script? Run `Launch_Cmdchest.bat` or:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\Cmdchest.ps1
```

## How it is built

```
Cmdchest.exe (C# launcher, embedded icon + version info)
   └─ extracts payload once to %LOCALAPPDATA%\Cmdchest\app
        ├─ Cmdchest.ps1        PowerShell + WPF application (UI, catalog, runner)
        ├─ locales/*.json      Translation packs (10 machine-assisted locales)
        ├─ cmdchest.ico        Application icon
        └─ cmdchest-transparent.png
```

- **UI:** WPF with a custom XAML layout, card-based catalog, dark sidebar, risk colour system, RTL switching.
- **Engine:** PowerShell 5.1 — `System.Diagnostics.Process` with async output queues, live streaming, process-tree stop.
- **Localization:** English and Arabic built in; other languages are data-driven JSON packs loaded at runtime, with per-string fallback to English.
- **Catalog:** a compact domain-specific `T` helper registers each tool with name, description, command, run mode, risk, timing, notes, prompts and undo.
- **Export:** tools can be emitted as standalone `.bat` files (including PowerShell `-EncodedCommand` wrapping for long scripts).
- **Assets:** logo processed into a transparent in-app mark and a multi-size `.ico`.

### Build from source

```powershell
# 1. Rebuild the executable (uses the .NET Framework C# compiler)
python build\build_exe.py

# 2. Optional: regenerate locale packs
$env:CMDOUT_STRINGS="$PWD\build\strings.json"
powershell -NoProfile -ExecutionPolicy Bypass -File Cmdchest.ps1 -NoElevate -DumpStrings
python build\translate.py
```

## For recruiters and hiring managers

Cmdchest is a compact showcase of end-to-end product engineering:

- **Systems thinking** — process orchestration, elevation, UAC fallback, safe process-tree termination, stdout/stderr handling.
- **Security mindset** — explicit risk tiers, confirmation gates, restore points, undo paths, no network calls or telemetry, transparent commands.
- **Product and UX craft** — 297 tools organised into 18 categories, live console, search, favorites, custom commands, accessible risk legend.
- **Internationalisation** — 12 languages including RTL layout, data-driven locale packs, graceful fallback.
- **Packaging and delivery** — a native launcher that embeds the payload and icon, extracts on demand, and ships as one executable.

## License

MIT — see [LICENSE](LICENSE).
