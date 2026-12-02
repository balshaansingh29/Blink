<div align="center">

<img src="assets/blink-logo.png" width="128" height="128" alt="Blink App Icon" />

# 👀 Blink

### *Keep your Mac's display awake **only while you're looking at it** — just like Face ID Attention Aware on iPhone.* ✨

🪶 Native macOS menu bar app • 🧠 On-device Apple Vision • 🔋 Ultra-low power • 🔒 100% private

<p>
  <a href="https://github.com/balshaansingh29/Blink/releases/latest">
    <img src="https://img.shields.io/github/v/release/balshaansingh29/Blink?label=Release&color=14b8a6&style=for-the-badge" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%20Sonoma%2B-111827?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 14 Sonoma or later" />
  <img src="https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Updates-In--App%20Auto--Install-34C759?style=for-the-badge" alt="In-App Auto-Updater" />
</p>

**[⬇️ Download v1.0](https://github.com/balshaansingh29/Blink/releases/latest)** • **[⚡ Terminal Install](#-terminal-install)** • **[✨ Features](#-features)** • **[💡 Modes & Camera Light](#-modes-and-the-camera-light)** • **[🔧 How It Works](#-how-it-works)** • **[🔨 Build from Source](#-build-from-source)**

</div>

---

## 👋 Meet Blink

Ever been deep into reading an article, recipe, or sheet music on your Mac — only for the screen to suddenly dim and go black? Traditional "keep awake" apps leave your screen burning all day even after you walk away.

**Blink** solves this gracefully:

- ⌨️ **Hands busy? Camera stays off.** While you're typing or moving the mouse, Blink never touches the camera.
- 🌙 **One quick glance before sleep (default).** In **Before sleep** mode, Blink waits quietly until right before your Mac would dim and sleep, takes a single tiny frame, and turns the camera straight back off — so the green camera light flashes only about once per sleep timeout!
- 🔐 **Private to the core.** Everything runs locally on your Mac with Apple's Vision framework (`VNDetectFaceRectanglesRequest`). No photos or video are ever saved, recorded, or sent anywhere.

---

## ⚡ Terminal Install

**Requirements:** macOS 14 Sonoma or later (Apple Silicon & Intel)

### 🚀 Option 1: One-Line Installer *(Recommended — No Homebrew Needed)*

Downloads the latest DMG from GitHub Releases, verifies its SHA-256 checksum, installs `Blink.app` into `/Applications`, and clears Gatekeeper quarantine automatically:

```bash
curl -fsSL https://raw.githubusercontent.com/balshaansingh29/Blink/main/Scripts/install.sh | bash
```

### 🍺 Option 2: Homebrew Cask *(One-Liner)*

Installs the pre-built release via [`balshaansingh29/homebrew-tap`](https://github.com/balshaansingh29/homebrew-tap) with zero quarantine hassle:

```bash
brew tap balshaansingh29/tap && brew install --cask --no-quarantine balshaansingh29/tap/blink
```

### 🧑‍💻 Option 3: Build & Install from Source

Clones the repository, compiles the Release binary with Xcode 16+ (Swift 6 strict concurrency), installs to `/Applications`, and launches Blink:

```bash
git clone https://github.com/balshaansingh29/Blink.git && cd Blink && xcodebuild -project Blink.xcodeproj -scheme Blink -configuration Release -destination 'platform=macOS' -derivedDataPath build clean build && ditto build/Build/Products/Release/Blink.app /Applications/Blink.app && open /Applications/Blink.app
```

---

## 📦 Manual Download

1. Grab [**Blink-v1.0.dmg**](https://github.com/balshaansingh29/Blink/releases/download/v1.0/Blink-v1.0.dmg) (or [**Blink-v1.0.zip**](https://github.com/balshaansingh29/Blink/releases/download/v1.0/Blink-v1.0.zip)) from [GitHub Releases](https://github.com/balshaansingh29/Blink/releases/latest).
2. Open the `.dmg` and drag **Blink.app** into your **Applications** folder.
3. Launch **Blink** and sail through the friendly five-step Welcome Guide. 🎉

> [!NOTE]
> **First-launch Gatekeeper prompt (manual browser download only):** Releases are ad-hoc signed. If macOS asks on first launch, right-click **Blink.app** → **Open** (or click **Open Anyway** in **System Settings → Privacy & Security**), or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Blink.app
> ```

### 🔄 Built-In Auto-Updater

Blink checks GitHub Releases automatically on launch (and periodically in the background), verifies the **SHA-256** checksum, swaps the app bundle in place, and relaunches itself cleanly. You can also check anytime from **Check for Updates…** in the menu bar or **Settings → About**.

---

## ✨ Features

| Feature | What It Does |
|---|---|
| 👁️ **Menu Bar Native** | Lives quietly in your menu bar (`LSUIElement`, no Dock clutter) with at-a-glance icons: `eye.fill` (keeping screen awake), `eye` (watching), `eye.slash` (paused). |
| 🧭 **5-Step Welcome Guide** | Walks you through setup (*Welcome → How it works → Camera access → When should Blink look? → Ready*). Blink never requests the camera until you complete it. |
| 📷 **Smart Camera Picker** | **Automatic** follows `AVCaptureDevice.systemPreferredCamera` (seamlessly switching to an external display webcam when your lid is closed or a Continuity Camera iPhone), or lock to any camera. |
| 🔋 **Battery Safeguards** | Automatically pauses in Low Power Mode, below 20% battery, when the screen is locked, or optionally whenever unplugged — and resumes automatically on AC power. |
| ⚙️ **Tabbed Settings** | Clean native tabs for **General** (live status card, quick pause, Open at login), **Detection**, **Battery**, **Privacy**, and **About** (auto-updater). |
| ⏱️ **Quick Controls** | Menu shortcuts for **Attention Aware** (`⌘E`), **Pause For** (`15 min / 1 h / 3 h`), **Check Mode**, **Detection Style**, **Camera**, **Settings** (`⌘,`), and **Check for Updates…**. |

---

## 💡 Modes and the Camera Light

Every camera check briefly lights up your Mac's camera indicator LED, so Blink lets you choose how often it peeks (**Settings › Detection** or the menu's **Check Mode**):

| | 🌙 Before sleep *(Default)* | ⚡ Continuous |
|---|---|---|
| **When it checks** | Stays off until ~30 s (adjustable, 15–90 s) before macOS would dim and sleep the display, then takes one frame (plus a second check if no face is seen). | Takes one frame every few seconds (default 4 s) once you've been idle for 20 s. |
| **How it keeps the screen on** | Calls `IOPMAssertionDeclareUserActivity` to reset the system idle timer and undim the display — holding nothing between checks. | Holds `PreventUserIdleDisplaySleep` while you're looking, releasing after the look-away grace period (default 8 s). |
| **Camera light** | Flashes roughly once per display sleep timeout. | Flashes on each polling interval while idle. |
| **Best for** | Everyday reading with minimal camera-light flashes. | Fast reaction with **Relaxed**, **Balanced**, or **Responsive** presets. |

**Good to know for Before-sleep mode:**
- Blink reads your active display-sleep timeout from `pmset -g` (which differs on battery vs. power adapter) and refreshes it every 5 minutes and on power changes. If macOS won't report it, Blink safely assumes 2 minutes (or lets you override it in Settings).
- If display sleep is set to **Never** or another app (like a video player or presentation) is already holding the screen awake, Blink keeps the camera completely off.
- If your screen starts dimming just before Blink checks, bump up **Check before sleep** in Settings.

---

## 📷 Choosing a Camera

Head to **Settings › Detection › Camera** (or the **Camera** submenu in the menu bar):

- ✨ **Automatic** follows `AVCaptureDevice.systemPreferredCamera`, so it adapts automatically when you close your MacBook lid at a desk monitor or use an iPhone via Continuity Camera.
- 🎯 Prefer one specific camera? Pick your built-in FaceTime camera, an external USB/Studio Display webcam, or your iPhone explicitly.
- ⏱️ External webcams and Continuity Cameras get a slightly longer warm-up (`0.8 s` vs. `0.35 s`) so exposure settles nicely before capture.

---

## 🔧 How It Works

| Step | Framework | What Happens |
|---|---|---|
| **A. Input idle** | `CoreGraphics` | Reads `CGEventSource.secondsSinceLastEventType(.combinedSessionState, …)` across keyboard, mouse, drag, and scroll events. Below threshold, camera stays off with zero assertions. |
| **B. Camera check** | `AVFoundation` | Spins up a lightweight `AVCaptureSession` (`.low` preset, falling back to `vga640x480`), warms up exposure (~350 ms), grabs one `CMSampleBuffer`, and tears down immediately. |
| **C. Attention** | `Vision` | Runs `VNDetectFaceRectanglesRequest` (rev 3) on a private serial utility queue. Confirms attention when `\|yaw\| ≤ 0.45 rad` (~25°) and `\|pitch\| ≤ 0.5 rad`. |
| **D. Display wake** | `IOKit` | Uses `IOPMAssertionDeclareUserActivity` (*Before sleep*) or `PreventUserIdleDisplaySleep` (*Continuous*), failing safe on errors so your Mac can always sleep. |
| **E. Safeguards** | `IOKit.ps`, `ProcessInfo` | Pauses immediately on Low Power Mode, battery `< 20%`, optional battery-only pause, screen lock, or display sleep — and resumes automatically when conditions clear. |

### 🧠 Architecture & Concurrency

- **Strict Swift 6 concurrency:** Built with `SWIFT_STRICT_CONCURRENCY=complete` and `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`.
- **`@MainActor` state:** [`AttentionController`](Blink/Core/AttentionController.swift), [`AppUpdater`](Blink/Core/AppUpdater.swift), [`DisplaySleepAssertion`](Blink/Core/DisplaySleepAssertion.swift), and [`PowerMonitor`](Blink/Core/PowerMonitor.swift) drive `@Observable` UI state.
- **Off-main capture pipeline:** [`CameraSampler`](Blink/Core/CameraSampler.swift) isolates all `AVFoundation` and `Vision` work on private serial queues; only `Sendable` [`AttentionCheckResult`](Blink/Core/CameraSampler.swift) values cross back to the main actor.
- **Battery-first loop:** The state machine sleeps until the next meaningful deadline (up to 30 s in Before-sleep mode) instead of polling at a fixed rate, coalesces rapid slider edits, and respects Reduce Motion.

---

## 🔨 Build from Source

**Requirements:** macOS 14+ · Xcode 16+

```bash
git clone https://github.com/balshaansingh29/Blink.git
cd Blink
./build.sh            # Release build (Swift 6 strict concurrency, warnings as errors)
./build.sh Debug      # Debug build
open build/Build/Products/Release/Blink.app
```

Or open `Blink.xcodeproj` in Xcode and hit **⌘R**. The project uses Xcode 16 synchronized folders (`PBXFileSystemSynchronizedRootGroup`), so any `.swift` file added under `Blink/` is picked up automatically.

---

## 📁 Project Layout

```text
Blink/
├── assets/
│   └── blink-logo.png                 # App logo used in README
├── Casks/
│   └── blink.rb                       # Homebrew Cask definition
├── Scripts/
│   └── install.sh                     # One-line curl terminal installer
├── Blink.xcodeproj/                   # Xcode 16+ project (objectVersion 77) + shared scheme
├── Config/
│   ├── Info.plist                     # LSUIElement, NSCameraUsageDescription
│   └── Blink.entitlements             # Hardened Runtime camera entitlement
├── Blink/
│   ├── App/
│   │   ├── BlinkApp.swift             # MenuBarExtra (.menu) + Settings scene
│   │   └── AppEnvironment.swift       # Shared controller & updater, windows, AppDelegate
│   ├── Core/
│   │   ├── AttentionController.swift  # Adaptive attention state machine
│   │   ├── AppUpdater.swift           # GitHub Releases auto-updater + SHA-256 verification
│   │   ├── CameraSampler.swift        # One-shot AVFoundation capture + Vision face pose
│   │   ├── CameraCatalog.swift        # Built-in / external / Continuity Camera discovery
│   │   ├── DisplaySleepSettings.swift # System display-sleep timeout reader (pmset -g)
│   │   ├── DisplaySleepAssertion.swift# IOKit assertion & user-activity wrapper
│   │   ├── PowerMonitor.swift         # Battery & Low Power Mode observer
│   │   └── InputIdleMonitor.swift     # CoreGraphics HID idle, lock & display state
│   ├── Views/
│   │   ├── MenuBarMenu.swift          # Native menu bar dropdown
│   │   ├── SettingsView.swift         # Five-tab Settings window
│   │   ├── OnboardingView.swift       # Five-step first-launch welcome flow
│   │   ├── UpdateView.swift           # In-app software update window
│   │   └── Components.swift           # Theme, animated eye mark, cards, shared controls
│   └── Assets.xcassets/               # AppIcon + AccentColor
├── build.sh                           # Release / Debug xcodebuild script
└── README.md
```
