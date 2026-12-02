# Blink

A macOS menu bar utility that keeps your display awake **only while you're looking at it**, like Face ID "Attention Aware" on iPhone. The camera is never touched while you're typing or using the mouse, and by default it is only used **once, just before your display would sleep**, so the camera's green light flashes about once per sleep timeout instead of constantly.

- macOS 14 Sonoma or later · Xcode 16+ · Swift 6 language mode, strict concurrency
- No Dock icon (`LSUIElement`), Hardened Runtime + camera entitlement, ad-hoc signed
- Built-in in-app auto-updater powered by GitHub Releases (with SHA-256 verification and automatic relaunch)

## Build & run

```bash
./build.sh            # Release build; fails on ANY compiler warning or error
./build.sh Debug
open build/Build/Products/Release/Blink.app
```

Or open `Blink.xcodeproj` in Xcode and press ⌘R. The project uses Xcode 16 synchronized folders, so any `.swift` file you add under `Blink/` is picked up automatically.

## Using it

**First launch** opens a five-step welcome guide: Welcome → How it works → Camera access (with a camera picker when more than one is connected) → When should Blink look? (Before sleep / Continuous, battery options) → You're all set (menu bar legend, Open at login). Blink does nothing, and never asks for the camera, until you finish it. You can reopen it any time from the menu or Settings.

**The menu** (click the eye): live status, today's stats, Attention Aware toggle (⌘E), Pause For 15 min / 1 h / 3 h, Check Mode, Detection Style presets (Continuous only), Camera, Disable on Battery, Settings… (⌘,), Check for Updates…, Welcome Guide, Quit (⌘Q).

**Settings** has five tabs: General (live status card, pause, open at login), Detection (mode, timing, camera; presets and sliders in Continuous), Battery (Disable on battery, low-battery auto-pause, live charge), Privacy (camera access and how it's used), About (version info and automatic software updates).

## Modes and the camera light

Every camera use turns on the hardware camera light, so Blink offers two modes (Settings › Detection, or the menu's **Check Mode**):

| | Before sleep (default) | Continuous |
|---|---|---|
| Camera use | Off until about 30 s (adjustable, 15-90 s) before macOS would dim and sleep the display, then one frame. A second frame follows if the first finds nobody. | Every few seconds (default 4 s) once you've been idle 20 s |
| If you're looking | Calls `IOPMAssertionDeclareUserActivity`, which restarts the system idle timer and undims the display. Nothing is held between checks. | Holds a `PreventUserIdleDisplaySleep` assertion until you look away for the grace period |
| Camera light | Flashes about once per sleep timeout | Flashes on every poll |
| Reaction time | Slow by design (acts once per sleep timeout) | Fast |

Before-sleep details:
- The display-sleep time is read from `pmset -g` (it differs on battery vs. power adapter) and re-read every 5 minutes and whenever power changes. If it can't be read, Blink assumes 2 minutes (the safe direction) and Settings lets you pick the real value. You can also override it there.
- If the display never sleeps, or another app (video, a presentation) is already holding it awake, the camera stays off.
- macOS dims the display a little before it sleeps. If your screen dims before Blink checks, increase **Check before sleep**.

## Choosing a camera

Settings › Detection › **Camera** (also in the menu): **Automatic** uses the camera macOS currently prefers (`AVCaptureDevice.systemPreferredCamera`), which follows an external display's webcam when the lid is closed and a nearby iPhone (Continuity Camera). Or pick the built-in camera, any external webcam, or an iPhone explicitly. The list updates when cameras are plugged in or out. External cameras and iPhones get a longer warm-up (0.8 s vs. 0.35 s) before the frame is taken.

## How it works

| Step | Framework | Behaviour |
|---|---|---|
| A: input idle | CoreGraphics | Every 2 s reads `CGEventSource.secondsSinceLastEventType(.combinedSessionState, …)` (minimum across key, mouse, drag and scroll events). Below the threshold (default 20 s), camera off and no power assertion. |
| B: camera check | AVFoundation | (Continuous mode) once idle, every poll interval (default 4 s); (Before-sleep mode) one check in the pre-sleep window: build a new `AVCaptureSession` (`.low` preset, falling back to `vga640x480`), `startRunning()`, wait about 350 ms for exposure to settle, take one `CMSampleBuffer`, `stopRunning()`, remove the input and output, and drop the session. |
| C: attention | Vision | `VNDetectFaceRectanglesRequest` (revision 3) on the same serial utility queue. Attention requires a face with \|yaw\| ≤ 0.45 rad (about 25°) and \|pitch\| ≤ 0.5 rad. Pitch is a little looser because a laptop camera sits above the screen. |
| D: keep display awake | IOKit | (Continuous) on attention, `IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep")`. On no attention, a look-away grace timer starts (default 8 s); when it expires, `IOPMAssertionRelease` so macOS dims and sleeps normally. |
| Safeguards | IOKit.ps, ProcessInfo | Event-driven (`IOPSNotificationCreateRunLoopSource` + `NSProcessInfoPowerStateDidChange`). In Low Power Mode, or on battery below 20%: cancel any capture in progress, release the assertion, pause. Optional **Disable on battery** (off by default) pauses whenever the Mac is unplugged, at any charge. Both resume automatically on AC. |

Extra power savers beyond the spec:
- No camera use while the screen is locked or the display is already asleep.
- Before-sleep mode skips the camera when the display never sleeps or another app is already holding it awake.
- The state machine sleeps until the next event it needs (poll due, grace expiry, or idle-threshold crossing) instead of ticking at a fixed rate.
- A failed camera check counts as "no attention", so the app fails safe and the display can still sleep.

Menu bar icon: `eye.fill` means holding the display awake; `eye` means monitoring; `eye.slash` means paused (manually, Low Power Mode, low battery, or no camera permission).

## Efficiency notes

- The status is only published when it actually changes, so the menu and windows aren't re-rendered on every idle tick.
- Rapid setting changes (dragging a slider) are coalesced into a single restart of the monitoring loop.
- In Before-sleep mode the loop sleeps until the next moment it matters (up to 30 s at a time, or 10 s while you're typing) instead of waking every 2 s.
- Animations (blinking eye, menu bar pulse) are skipped when Reduce Motion is on, and only run while their window is visible.

## Concurrency model

- `AttentionController`, `AppUpdater`, `DisplaySleepAssertion`, and `PowerMonitor`: `@MainActor`. All UI state lives in `@Observable` controllers, and the state machine is one main-actor `Task` loop.
- `CameraSampler`: all AVFoundation and Vision work runs on one private serial `DispatchQueue` (`.utility`). Sample buffers arrive on a second serial queue so the work queue can block waiting for one frame. The main actor only ever `await`s a `Sendable` `AttentionCheckResult`, and no pixel buffers cross actors.
- The two classes that touch AVFoundation (and `UpdateDownloader` for `URLSessionDownloadDelegate`) are `@unchecked Sendable`. Their mutable state is protected by `NSLock`, or confined to the work queue.

## Project layout

```
Blink.xcodeproj/        project (objectVersion 77) + shared scheme
Config/Info.plist                LSUIElement, NSCameraUsageDescription
Config/Blink.entitlements        Hardened Runtime device.camera
Blink/App/BlinkApp.swift               MenuBarExtra (.menu) + Settings scene
Blink/App/AppEnvironment.swift         shared controller & updater, windows, AppDelegate
Blink/Core/AttentionController.swift   state machine
Blink/Core/AppUpdater.swift            GitHub Releases auto-updater
Blink/Core/CameraSampler.swift         one-shot capture + Vision
Blink/Core/CameraCatalog.swift         built-in / external / Continuity cameras
Blink/Core/DisplaySleepSettings.swift  reads the system display-sleep time (pmset)
Blink/Core/DisplaySleepAssertion.swift IOPMAssertion + declare-user-activity wrapper
Blink/Core/PowerMonitor.swift          battery / Low Power Mode
Blink/Core/InputIdleMonitor.swift      CG idle time, lock & display state
Blink/Views/MenuBarMenu.swift          dropdown menu
Blink/Views/SettingsView.swift         tabbed Settings window
Blink/Views/OnboardingView.swift       first-launch welcome guide
Blink/Views/UpdateView.swift           software update window
Blink/Views/Components.swift           theme, eye mark, preset cards, shared rows
Blink/Assets.xcassets                  app icon + accent colour
build.sh                         xcodebuild + zero-warning gate
```
