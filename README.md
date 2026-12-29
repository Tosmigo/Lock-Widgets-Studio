<div align="center">

<img src="Resources/Logo.png" alt="Lock Widgets Studio Logo" width="128" height="128" />

# Lock Widgets Studio

**Native macOS Desktop & Lock Screen (SkyLight Level 400) Widget Studio — 56 modular widgets, 7 integration categories, 5 Universal Connectors, real-time Spotify Song Color sync, Bambu Lab 20fps camera, and built-in automatic updates.**

[![Latest Release](https://img.shields.io/github/v/release/Tosmigo/Lock-Widgets-Studio?style=flat-square&color=00c896)](https://github.com/Tosmigo/Lock-Widgets-Studio/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-13.0%2B%20Universal%20(Apple%20Silicon%20%2B%20Intel)-blue?style=flat-square)](https://github.com/Tosmigo/Lock-Widgets-Studio/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-purple?style=flat-square)](LICENSE)

[**Download Latest Release (.zip)**](https://github.com/Tosmigo/Lock-Widgets-Studio/releases/latest) · [**Report Bug / Request Widget**](https://github.com/Tosmigo/Lock-Widgets-Studio/issues)

</div>

---

## Highlights

- **Dual Desktop + Lock Screen (SkyLight Level 400) Engine**: Widgets float cleanly above your wallpaper when unlocked and persist right on the macOS Lock Screen without ever stealing keyboard focus from the unlock password field.
- **Live 1:1 Multi-Monitor Studio Editor (`⌥⌘E`)**:
  - Drag and 8-point resize any box directly on your display with magnetic alignment guides & snap-to-grid.
  - **Clear Screen** button temporarily hides all other apps so you can compose widgets against your wallpaper.
  - Independent, movable **Add Widgets** and **Per-Box Inspector** floating utility windows draggable onto **any monitor** (auto-dimming to 18% and becoming click-through while you drag widgets underneath).
- **Deep Per-Widget Visual Customization**:
  - Per-box **Color Source**: `Auto`, **Spotify Song Color** (live album tint), **Spotify Song Accent Only**, `Weather Sky Color`, or `Custom Colors`, plus a global **Spotify Song Sync** preset.
  - Glass blur materials, gradient angle (`0°–360°`), outer accent glow, breathing active pulse, compact/headerless mode, custom background images/textures, **Lock-Screen Privacy Redaction**, **Desktop Hover Auto-Dim**, per-widget refresh intervals, and a subtle hover-only desktop Refresh button.
- **Left-Sidebar Control Center**: Resizable `NavigationSplitView` Settings with Basic Settings, live **Refresh & Health Diagnostics** (`NWPathMonitor` + auto-wake recovery), searchable Integrations directory with **Test** & **+ Add Widget**, and **Updates & GitHub**.
- **Built-In Automatic Updates**: Checks GitHub Releases automatically, verifies downloads cryptographically via **CryptoKit SHA-256 (`SHA256SUMS.txt`)**, atomically swaps the `.app` bundle, and relaunches while preserving all saved profiles & private credentials.

---

## 56 Modular Widgets Across 7 Categories + 5 Universal Connectors

| Category | Built-In Integrations & Widgets |
| :--- | :--- |
| **Universal Connectors** | Generic **REST/JSON API** (custom headers, multi-path dot extraction, sparklines) & Shell, **Local HTTP Webhook Receiver** (Zapier/Make/n8n/IFTTT/scripts), **Generic MQTT Client** (TCP 1883 / TLS 8883 + publish toggle), **RFC 5545 iCal (`.ics`)** & **RSS/Atom**, **Sandboxed Transparent HTML / WebView** |
| **Essentials & Productivity** | Clock & Date, Open-Meteo / OWM Weather, Air Quality & Pollen (Open-Meteo / IQAir), **Notion Calendar** (+ seamless Apple Calendar & `.ics` merge), native **Apple Calendar & Reminders (EventKit)**, To-Do & Countdown, Todoist (live check-off), TickTick, Trello, Asana, Obsidian Local REST, Gmail, Outlook, Slack, Discord, Teams, Photo Frame (Local / Unsplash / Immich), Commute ETA & 17TRACK/AfterShip, World Clocks, Mini Calendar, Scratchpad, Multi-Countdown, Quotes |
| **Smart Home, IoT & Energy** | **Home Assistant** (live sensors + interactive toggles), Philips Hue, Shelly (live watts + toggle), WLED, Govee, Nanoleaf, SwitchBot, SmartThings, Frigate NVR & RTSP/MJPEG Live Cameras, Enphase Solar, SolarEdge, Octopus Energy, Tesla |
| **Media, Entertainment & Gaming** | **Spotify+** (draggable seek slider, real `/v1/me/library` Liked Songs sync, live album colors, LRCLIB synced lyrics), **Apple Music**, Plex, Tautulli, Jellyfin, Emby, Audiobookshelf, Twitch, Last.fm, Trakt, Letterboxd, pure-Swift **Minecraft Java Server Ping (`25565`)**, Steam, Riot Games |
| **Finance, News & Sports** | **Yahoo Finance** (free + intraday sparklines), Finnhub, Alpha Vantage, **CoinGecko**, Coinbase, Binance, **ECB Currency FX** (free), YNAB, Firefly III, **Reddit & Hacker News** (free), **Formula 1 Standings & Next GP** (free), **ESPN Live Scores** (free) |
| **Health, Fitness & Habits** | Strava, Oura Ring, Fitbit, **Duolingo Daily Streak** (free), Habitica, WakaTime, built-in Pomodoro & Stopwatch |
| **AI, Makers & Creators** | **Bambu Lab 3D Printers** (Cloud/LAN MQTT, auto-refreshing print thumbnails, VideoToolbox 20fps RTSPS/TLS camera), **Multi-Host Ollama AI**, OpenRouter (+ live credit balance), OpenAI, Anthropic Claude, Google Gemini, LM Studio, ComfyUI & Automatic1111 queue/VRAM, Klipper Moonraker, OctoPrint, PrusaLink, ESPHome, Stripe, YouTube Studio, Gumroad, Patreon, Shopify |
| **Dev, IT & Self-Hosted** | GitHub, GitLab, Linear, Jira, Vercel, Cloudflare, Sentry, **Local Docker Containers** (+ Start/Stop), Glances, Proxmox VE, Portainer, Uptime Kuma, UptimeRobot, TrueNAS/Synology, Pi-hole, AdGuard Home, Sonarr/Radarr/Lidarr, qBittorrent/Transmission, System Vitals, Deep Hardware & Bluetooth Batteries, Network/Tailscale/VPN/Ping, Audio Volume & Device Switcher, Caffeine, Quick Launcher |

---

## Installation

### Option 1: Download Prebuilt Universal App (Recommended)
1. Download **`Lock-Widgets-Studio-vX.Y.Z-macOS-Universal.zip`** from [**GitHub Releases**](https://github.com/Tosmigo/Lock-Widgets-Studio/releases/latest) (works natively on both **Apple Silicon** and **Intel** Macs running macOS 13.0+).
2. Unzip and move **`Lock Widgets Studio.app`** into `/Applications` or `~/Applications`.
3. First launch (ad-hoc signed open-source app): right-click **`Lock Widgets Studio.app`** → **Open**, or run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Lock Widgets Studio.app"
   ```
4. Future updates install automatically in-app from **Menu Bar → Control Center → Updates & GitHub**!

### Option 2: Build from Source
Requires macOS 13+ with Xcode / Swift 5.9+:
```bash
git clone https://github.com/Tosmigo/Lock-Widgets-Studio.git
cd Lock-Widgets-Studio
./scripts/build_and_install.sh
```

---

## Privacy & Credentials
All API tokens, integration credentials, and layout profiles are stored strictly locally in `~/Library/Application Support/UltrawideLockWidgets/config.json` with `0600` owner-only file permissions. Exported layout profiles automatically exclude all credentials.

---

## Automated Releases (Maintainers)
Pushing any version tag (e.g., `git tag v3.2.0 && git push --tags`) triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which runs `swift test`, builds a Universal (`arm64` + `x86_64`) macOS app bundle, generates `SHA256SUMS.txt`, and publishes the GitHub Release — immediately notifying all installed users via the built-in AutoUpdater!

## License
MIT — see [LICENSE](LICENSE).
