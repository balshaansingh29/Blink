<div align="center">

<img src="assets/blink-logo.png" width="128" height="128" alt="Blink App Icon" />

# Blink

### *Keep your Mac's display awake **only while you're looking at it** — like Face ID Attention Aware on iPhone.*

Native macOS menu bar utility • On-device Apple Vision • Ultra-low power • Zero third-party dependencies

<p>
  <a href="https://github.com/balshaansingh29/Blink/releases/latest">
    <img src="https://img.shields.io/github/v/release/balshaansingh29/Blink?label=Release&color=14b8a6&style=for-the-badge" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%20Sonoma%2B-111827?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 14 Sonoma or later" />
  <img src="https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Updates-In--App%20Auto--Install-34C759?style=for-the-badge" alt="In-App Auto-Updater" />
</p>

[Download v1.0](https://github.com/balshaansingh29/Blink/releases/latest) • [Terminal Install](#terminal-install) • [Features](#features) • [Modes & Camera Light](#modes-and-the-camera-light) • [How It Works](#how-it-works) • [Build from Source](#build-from-source)

</div>

---

## Overview

Traditional "keep awake" utilities force your display to stay on indefinitely — even after you walk away. **Blink** replaces blind timers with lightweight, on-device attention awareness:

- **Zero camera use while you type or move the mouse.** CoreGraphics input-idle monitoring keeps the camera completely off whenever you're actively using your Mac.
- **One glance before sleep (default).** In **Before sleep** mode, Blink stays dark until shortly before macOS would dim and sleep the display, captures a single low-resolution frame, and immediately shuts off the camera — so the hardware camera light only flashes about once per sleep timeout.
- **Private & local by design.** Attention detection runs entirely on-device using Apple's Vision framework (`VNDetectFaceRectanglesRequest`). Frames are analyzed in memory and never saved, recorded, or transmitted.

---

## Terminal Install

**Requirements:** macOS 14 Sonoma or later (Apple Silicon & Intel)

### Option 1: One-Line Installer *(Recommended — No Homebrew Needed)*

Downloads the latest DMG from GitHub Releases, verifies its SHA-256 checksum, installs `Blink.app` into `/Applications`, and clears Gatekeeper quarantine automatically:

```bash
curl -fsSL https://raw.githubusercontent.com/balshaansingh29/Blink/main/Scripts/install.sh | bash
```

### Option 2: Homebrew Cask *(One-Liner)*

Installs the pre-built release via [`balshaansingh29/homebrew-tap`](https://github.com/balshaansingh29/homebrew-tap) without quarantine prompts:

```bash
brew tap balshaansingh29/tap && brew install --cask --no-quarantine balshaansingh29/tap/blink
```

### Option 3: Build & Install from Source

Clones the repo, compiles the Release binary with Xcode 16+ (Swift 6 strict concurrency), installs to `/Applications`, and launches Blink:

```bash
git clone https://github.com/balshaansingh29/Blink.git && cd Blink && xcodebuild -project Blink.xcodeproj -scheme Blink -configuration Release -destination 'platform=macOS' -derivedDataPath build clean build && ditto build/Build/Products/Release/Blink.app /Applications/Blink.app && open /Applications/Blink.app
```

---

## Manual Download

1. Download [**Blink-v1.0.dmg**](https://github.com/balshaansingh29/Blink/releases/download/v1.0/Blink-v1.0.dmg) (or [**Blink-v1.0.zip**](https://github.com/balshaansingh29/Blink/releases/download/v1.0/Blink-v1.0.zip)) from [GitHub Releases](https://github.com/balshaansingh29/Blink/releases/latest).
2. Open the `.dmg` and drag **Blink.app** into **Applications**.
3. Launch **Blink** and complete the five-step Welcome Guide.

> [!NOTE]
> **First-launch Gatekeeper prompt (manual download only):** Releases are ad-hoc signed. If macOS displays a warning after downloading manually via browser, right-click **Blink.app** → **Open** (or allow it in **System Settings → Privacy & Security**), or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Blink.app
> ```

### Built-In Auto-Updater

Blink checks GitHub Releases automatically on launch (and periodically in the background), verifies the downloaded package's **SHA-256** digest, installs the new bundle in place, and relaunches seamlessly. You can also check manually anytime via **Check for Updates…** in the menu bar or **Settings → About**.

---

## Features

| Area | Details |
|---|---|
| **Menu Bar Utility** | Runs quietly in the menu bar (`LSUIElement`, no Dock icon) with status-aware eye icons: `eye.fill` (holding display awake), `eye` (monitoring), `eye.slash` (paused). |
| **Five-Step Onboarding** | Guided setup (*Welcome → How it works → Camera access → When should Blink look? → Ready*). Blink never touches the camera until onboarding is finished. |
| **Camera Picker** | **Automatic** follows `AVCaptureDevice.systemPreferredCamera` (seamlessly switching to an external display webcam when the lid is closed or a Continuity Camera iPhone), or pin a specific camera. |
| **Power Safeguards** | Event-driven monitoring (`IOPSNotificationCreateRunLoopSource` + `NSProcessInfoPowerStateDidChange`) automatically pauses in Low Power Mode, on battery below 20%, on screen lock, or optionally whenever unplugged. |
| **Tabbed Settings** | **General** (live status card, quick pause, Open at login), **Detection** (mode, timing, camera), **Battery**, **Privacy**, and **About** (auto-updater controls). |
| **Quick Controls** | Global menu actions for Attention Aware (`⌘E`), Pause For `15 min / 1 h / 3 h`, Check Mode, Detection Style presets, Camera selection, Settings (`⌘,`), and Check for Updates. |

---

## Modes and the Camera Light

Every camera check briefly illuminates the Mac's hardware camera indicator light, so Blink provides two modes (configurable in **Settings › Detection** or the menu's **Check Mode**):

| | Before sleep *(Default)* | Continuous |
|---|---|---|
| **Camera usage** | Stays off until ~30 s (adjustable, 15–90 s) before macOS would dim and sleep the display, then captures one frame (plus a second check if no face is found). | Captures one frame every few seconds (default 4 s) once you've been idle for 20 s. |
| **Display wake mechanism** | Calls `IOPMAssertionDeclareUserActivity`, restarting the system idle timer and undimming the display without holding an assertion between checks. | Holds `PreventUserIdleDisplaySleep` while attention is confirmed, releasing after the look-away grace period (default 8 s). |
| **Camera indicator light** | Flashes roughly once per display sleep timeout. | Flashes on each polling interval while idle. |
| **Best for** | Everyday reading and minimal camera-light distraction. | Rapid response with **Relaxed**, **Balanced**, or **Responsive** presets. |

**Before-sleep behavior:**
- Reads the active display-sleep timeout from `pmset -g` (which differs on battery vs. AC power), refreshing every 5 minutes and on power source changes. If unreadable, Blink assumes 2 minutes (or lets you override it in Settings).
- Skips camera checks automatically if display sleep is set to **Never** or another app (video player, presentation) is already holding the display awake.
- Increase **Check before sleep** in Settings if your screen dims slightly before Blink checks.

---

## Choosing a Camera

In **Settings › Detection › Camera** (or the menu bar **Camera** submenu):

- **Automatic** tracks `AVCaptureDevice.systemPreferredCamera`, adapting when you close your MacBook lid with an external monitor or use a nearby iPhone via Continuity Camera.
- You can explicitly lock Blink to the built-in camera, a specific external USB/Studio Display webcam, or an iPhone.
- External cameras and Continuity Cameras receive a longer warm-up window (`0.8 s` vs. `0.35 s`) so exposure settles before capture.

---

## How It Works

| Step | Framework | Behaviour |
|---|---|---|
| **A. Input idle** | `CoreGraphics` | Reads `CGEventSource.secondsSinceLastEventType(.combinedSessionState, …)` across keyboard, mouse, drag, and scroll events. Below threshold, camera stays off with zero assertions. |
| **B. Camera check** | `AVFoundation` | Builds an ephemeral `AVCaptureSession` (`.low` preset, falling back to `vga640x480`), warms up exposure (~350 ms), grabs one `CMSampleBuffer`, stops, and tears down the session. |
| **C. Attention** | `Vision` | Runs `VNDetectFaceRectanglesRequest` (rev 3) on a private serial utility queue. Confirms attention when `|yaw| ≤ 0.45 rad` (~25°) and `|pitch| ≤ 0.5 rad`. |
| **D. Display wake** | `IOKit` | Uses `IOPMAssertionDeclareUserActivity` (*Before sleep*) or `PreventUserIdleDisplaySleep` (*Continuous*), failing safe on errors so the display can still sleep. |
| **E. Safeguards** | `IOKit.ps`, `ProcessInfo` | Suspends immediately on Low Power Mode, battery `< 20%`, optional battery-only pause, screen lock, or display sleep, and resumes automatically when conditions clear. |

### Architecture & Concurrency

- **Strict Swift 6 concurrency:** `SWIFT_STRICT_CONCURRENCY=complete` and `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`.
- **`@MainActor` state:** [`AttentionController`](Blink/Core/AttentionController.swift), [`AppUpdater`](Blink/Core/AppUpdater.swift), [`DisplaySleepAssertion`](Blink/Core/DisplaySleepAssertion.swift), and [`PowerMonitor`](Blink/Core/PowerMonitor.swift) drive `@Observable` UI state.
- **Off-main capture pipeline:** [`CameraSampler`](Blink/Core/CameraSampler.swift) isolates all `AVFoundation` and `Vision` work on private serial queues; only `Sendable` [`AttentionCheckResult`](Blink/Core/CameraSampler.swift) values cross back to the main actor.
- **Power efficiency:** The state machine sleeps until the next meaningful deadline (up to 30 s in Before-sleep mode) instead of fixed-rate polling, coalesces rapid slider edits, and respects Reduce Motion.

---

## Build from Source

**Requirements:** macOS 14+ · Xcode 16+

```bash
git clone https://github.com/balshaansingh29/Blink.git
cd Blink
./build.sh            # Release build (Swift 6 strict concurrency, warnings as errors)
./build.sh Debug      # Debug build
open build/Build/Products/Release/Blink.app
```

Or open `Blink.xcodeproj` in Xcode and press **⌘R**. The project uses Xcode 16 synchronized folders (`PBXFileSystemSynchronizedRootGroup`), so files added under `Blink/` are picked up automatically.

---

## Project Layout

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
