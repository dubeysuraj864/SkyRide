<div align="center">

<img src="Assets/skyride_mascot_logo.png" width="128" height="128" alt="SkyRide Icon" />

# SkyRide

**A minimalist, Siri-inspired native macOS voice & AI desktop assistant powered by local Ollama (`qwen2.5:3b`).**

Summon **Sky** anywhere with **`⌥ Space`**, or let the floating mascot listen hands-free with adaptive voice thresholds.

**[🌐 Live Landing Page](https://dubeysuraj864.github.io/SkyRide/)** • **[⬇️ Download DMG](https://github.com/dubeysuraj864/SkyRide/releases/latest/download/SkyRide.dmg)** • **[★ Star on GitHub](https://github.com/dubeysuraj864/SkyRide)**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-orange?style=flat-square&logo=swift)
![Local AI](https://img.shields.io/badge/AI-Ollama%20%28Local%29-0ea5e9?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)

</div>

---

## Screenshot

<p align="center">
  <img src="docs/screenshots/skyride_preview.jpg" alt="SkyRide Floating Assistant on macOS Desktop" width="100%" />
</p>

---

## Features

- **Minimal Floating Sky Mascot**
  - Draggable, zero-flicker floating assistant with smooth voice-reactive poses & breathing.
  - **Tap:** toggle continuous hands-free listening
  - **Drag:** reposition anywhere across displays (saved across launches, clamped inside visible screen bounds)
  - **Hold (`0.45s`):** open the quick Type Command pill
  - **Right-click:** Pause/Start, Type Command, Reset to Top-Left, Settings, Quit
  - Respects macOS **Reduce Motion** and includes **VoiceOver** labels.
- **100% Local AI Multi-Step Planning (`Ollama`)**
  - Uses **`qwen2.5:3b`** locally at `http://localhost:11434` — private, free, and no API key required.
  - Injects **live macOS context** into every prompt: frontmost app, active browser, open Chrome windows/tabs, connected display count, and the **live list of every app installed on your Mac** (so custom apps like `eqMac`, `Antigravity IDE`, `Grok Build`, etc. always resolve!).
  - Optional cloud providers (**Gemini** / **OpenAI**) available in **Settings…**.
- **Continuous Hands-Free Listening**
  - Adaptive ambient noise floor, configurable **Voice Threshold** (live meter in Settings) and **Silence Auto-Run Delay** (`2.2s` default).
  - Echo suppression pauses recognition while Sky speaks aloud.
  - Accent/STT normalization (`SpeechNormalizer`) fixes common homophones, spelled-out numbers, and self-corrections (`"volume 35, not 50"`).
- **Full Browser, Tab & In-Page Control (Chrome & Safari)**
  - Site-specific search chaining (`"open YouTube and search Ashneer Grover"`, `"open GitHub and search skyride"`).
  - Open 1st/2nd/3rd/4th/5th **video or search result** (`"open first video"`, `"play second video"`) — uses JS when enabled, with direct window-bounds coordinate click fallback.
  - Content-aware window/tab closing & switching (`"close the window which has YouTube opened"`, `"close the GitHub tab"`).
  - Native Chrome profile picker selection (`"choose middle profile"`, `"guest mode"`).
  - Tabs, incognito, back/forward/reload, smooth scrolling, zoom, find, DevTools, bookmarks, history.
- **Precision Window Tiling & Multi-Monitor Movement**
  - Exact Cocoa → Quartz top-left coordinate conversion relative to the primary display (works accurately when external monitors are positioned above, below, left, or right!).
  - `"move Chrome to my external monitor"`, `"move back to MacBook"`, `"open one more Chrome window at the right side"`, `"split two Chrome windows"`, `"put Chrome on the left half and Antigravity IDE on the right half"`.
- **Natural 3-Tier Female Voice Engine**
  1. **Gemini Native TTS (`Sulafat`)** — when a Gemini API key is configured in Settings
  2. **Edge Neural TTS (`en-US-AvaNeural`)** — free, human-like neural voice when `edge-tts` is installed
  3. **macOS Enhanced Female Voice Fallback** — filters out robotic `eloquence` voices
- **Safety Policy & Instant Execution**
  - Executes commands immediately by default; optional **`Ask confirmation before risky actions`** toggle in **Settings…**.
  - Always blocks catastrophic shell commands (`rm -rf /`, `mkfs`, `diskutil erase`, fork bombs, `curl | sh`).
  - Single-instance guard and `1.5s` duplicate speech callback deduplication.

---

## Local Setup Requirements

SkyRide runs **100% locally**. Install these once:

### 1. Install Ollama & Pull `qwen2.5:3b` (Required for AI)

```bash
brew install ollama
brew services start ollama
ollama pull qwen2.5:3b
```

Verify Ollama is responding:
```bash
ollama list
curl http://localhost:11434/api/tags
```

### 2. Optional: Free Neural Woman Voice (`edge-tts`)

```bash
python3 -m pip install --user edge-tts
```

*(Or add a Gemini API key in **Settings…** to use Gemini's **`Sulafat`** voice + `gemini-3-flash-preview`.)*

### 3. Install & Launch SkyRide

Download `SkyRide.dmg` from Releases, drag **SkyRide.app** to **Applications**, and open it.

> Because the app is ad-hoc signed, if macOS Gatekeeper blocks first launch, run:
> ```bash
> xattr -cr /Applications/SkyRide.app
> ```

### 4. Grant macOS Permissions (One-Time)

On first launch, SkyRide's **Permissions** window helps you enable:
1. **Microphone** — hear your voice commands
2. **Speech Recognition** — transcribe speech into text
3. **Accessibility** — tile non-scriptable windows, click UI elements, send shortcuts
4. **Automation** — control Google Chrome, Safari, Music, and System Events

*(Optional for exact ad-free YouTube/Google DOM selection):*
In Google Chrome: **View → Developer → Allow JavaScript from Apple Events**.

You can reopen the Permissions window anytime from the **menu bar icon → Permissions…**.

---

## Example Voice Commands

- `"Open YouTube and search Ashneer Grover, then open Slack"`
- `"Open second video"` / `"Open first result"`
- `"Close the window which has YouTube opened"`
- `"Open one more Chrome window at the right side"`
- `"Move Chrome to my external monitor"` / `"Move back to MacBook"`
- `"Put Chrome on the left half and Antigravity IDE on the right half"`
- `"Choose middle profile"` *(on Chrome profile picker)*
- `"Open EQMac"` / `"Open settings bluetooth"` / `"Close system settings"`
- `"Set volume to 35 percent"` / `"Toggle dark mode"` / `"Take a screenshot"`
- `"Play music"` / `"Pause"` / `"Next song"`
- `"Copy"` / `"Paste"` / `"Undo"` / `"Open Downloads"` / `"What time is it?"`

---

## Build From Source & Create DMG

**Requirements:** macOS 14+, Xcode / Swift 5.10+ Command Line Tools.

```bash
git clone https://github.com/dubeysuraj864/SkyRide.git
cd SkyRide
chmod +x scripts/build-app.sh
./scripts/build-app.sh release
```

Outputs:
- `dist/SkyRide.app` — ad-hoc signed release bundle with `SkyRide.icns`
- `dist/SkyRide.dmg` — drag-to-install macOS disk image

---

## Project Structure

```text
Sources/SkyRide/
├── App/          # SkyRideApp, AppState, PermissionsManager
├── Automation/   # AppleScriptRunner, BrowserController, WindowManager,
│                 # ScreenInteraction, SystemController, AutomationEngine
├── Brain/        # SpeechNormalizer, LocalPlanner, LLMPlanner,
│                 # ActionPlanner, ContextMemory, SafetyPolicy
├── Hotkey/       # GlobalHotkey (Carbon ⌥ Space)
├── Models/       # SkyAction, SkySettings
├── UI/           # SiriOrbView, OverlayView, FloatingPanel,
│                 # SettingsView, PermissionsOnboardingView
└── Voice/        # VoiceEngine, SpeechOutput, GeminiTTS
```

---

## Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`⌥ Space`** | Toggle continuous listening |
| **`Esc`** | Close Type Command pill |
| **Hold orb (`0.45s`)** | Open Type Command pill |
| **Right-click orb** | Quick menu (Pause/Start, Type, Reset Position, Settings, Quit) |

---

## License

MIT — built by [@dubeysuraj864](https://github.com/dubeysuraj864).
