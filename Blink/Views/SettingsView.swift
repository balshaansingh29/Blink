//
//  SettingsView.swift
//  Blink
//
//  Tabbed Settings window (SwiftUI `Settings` scene, ⌘, or from the menu).
//

import AppKit
import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Bindable var controller: AttentionController
    @Bindable var updater: AppUpdater
    @Bindable var environment: AppEnvironment
    var showWelcome: () -> Void
    var showUpdater: (Bool) -> Void

    var body: some View {
        TabView(selection: $environment.selectedSettingsTab) {
            GeneralTab(controller: controller, showWelcome: showWelcome)
                .frame(height: 690)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            KeepAwakeTab(controller: controller)
                .frame(height: 620)
                .tabItem { Label("Keep Awake", systemImage: "cup.and.saucer") }
                .tag(SettingsTab.keepAwake)
            DetectionTab(controller: controller)
                .frame(height: 750)
                .tabItem { Label("Detection", systemImage: "eye") }
                .tag(SettingsTab.detection)
            BatteryTab(controller: controller)
                .frame(height: 470)
                .tabItem { Label("Battery", systemImage: "battery.75") }
                .tag(SettingsTab.battery)
            PrivacyTab(controller: controller)
                .frame(height: 440)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
                .tag(SettingsTab.privacy)
            AboutTab(updater: updater, showWelcome: showWelcome, showUpdater: showUpdater)
                .frame(height: 450)
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .frame(width: 580)
        .onAppear {
            NSApp.activate()
            controller.refreshCameraAuthorization()
            controller.refreshEnvironment()
        }
    }
}

// MARK: - General

private struct GeneralTab: View {
    @Bindable var controller: AttentionController
    var showWelcome: () -> Void

    var body: some View {
        Form {
            Section {
                StatusCard(controller: controller)
            }

            Section {
                Toggle(isOn: $controller.isEnabled) {
                    Text("Attention Aware")
                    Text(controller.detectionTarget == .person
                         ? "Keep the display awake while someone is in front of it."
                         : "Keep the display awake while you're looking at it.")
                }
                .disabled(!controller.hasCompletedOnboarding)

                LabeledContent("Pause") {
                    if controller.isTemporarilyPaused {
                        Button("Resume Now") { controller.resume() }
                    } else {
                        Menu("Pause For…") {
                            Button("15 Minutes") { controller.pause(for: 15 * 60) }
                            Button("1 Hour") { controller.pause(for: 60 * 60) }
                            Button("3 Hours") { controller.pause(for: 3 * 60 * 60) }
                        }
                        .fixedSize()
                        .disabled(!controller.isEnabled || !controller.hasCompletedOnboarding)
                    }
                }
            }

            Section("Menu Bar") {
                Picker("Icon style", selection: $controller.menuBarIconStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Toggle(isOn: $controller.showMenuBarCountdown) {
                    Text("Show countdown next to icon")
                    Text("Displays remaining Keep Awake time beside the menu bar icon.")
                }
                Toggle(isOn: $controller.rightClickTogglesKeepAwake) {
                    Text("Right-click icon to toggle Keep Awake")
                    Text("Starts or stops indefinite Keep Awake without opening the menu.")
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        Menu("Preview") {
                            Button("Peek Check") { controller.previewMascot(.peekingCheck, duration: 2.6) }
                            Button("Happy Confirmed") { controller.previewMascot(.happyConfirmed, duration: 2.2) }
                            Button("Caffeinated") { controller.previewMascot(.caffeinated("15m"), duration: 2.8) }
                            Button("Sleepy Yawn") { controller.previewMascot(.sleepyZzz, duration: 2.4) }
                            Button("Wave Hello") { controller.previewMascot(.waving, duration: 2.4) }
                        }
                        .fixedSize()
                        Toggle("", isOn: $controller.showNotchMascot)
                            .labelsHidden()
                    }
                } label: {
                    Text("Notch mascot animations")
                    Text(controller.mascotOnlyWhenPeekingOrCaffeinated
                         ? "Your notch buddy appears only during camera peeks and Keep Awake sessions."
                         : "Your notch buddy peeks only during inactivity — on checks, Keep Awake, and ambient moments.")
                }

                if controller.showNotchMascot {
                    Picker("Mascot buddy", selection: $controller.selectedMascot) {
                        ForEach(MascotCharacter.allCases) { character in
                            Text("\(character.name) (\(character.tagline))").tag(character)
                        }
                    }

                    Toggle(isOn: $controller.mascotOnlyWhenPeekingOrCaffeinated) {
                        Text("Only when peeking or caffeinated")
                        Text("Show only during camera checks and Keep Awake sessions — never pop out unprompted.")
                    }
                }
            }

            Section {
                Toggle("Open Blink at login", isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                ))
                if let error = controller.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Color.orange)
                }
                LabeledContent("Welcome guide") {
                    Button(controller.hasCompletedOnboarding ? "Show Again…" : "Finish Setup…", action: showWelcome)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Keep Awake (Caffeine / Amphetamine)

private struct KeepAwakeTab: View {
    @Bindable var controller: AttentionController

    @State private var customHours = 0
    @State private var customMinutes = 45

    private var customTotalSeconds: TimeInterval {
        TimeInterval(customHours * 3600 + customMinutes * 60)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: controller.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(controller.isKeepAwakeActive ? Color.green : Theme.teal)
                        .frame(width: 40, height: 40)
                        .background(
                            (controller.isKeepAwakeActive ? Color.green : Theme.teal).opacity(0.14),
                            in: Circle()
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(sessionHeadline)
                            .font(.headline)
                        Text(sessionSubheadline)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if controller.isManualKeepAwakeActive {
                        Button("Stop") {
                            controller.stopKeepAwake()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    } else {
                        Button("Indefinite") {
                            controller.startKeepAwakeIndefinitely()
                        }
                        .disabled(!controller.hasCompletedOnboarding)
                    }
                }
                .padding(.vertical, 2)

                if let progress = controller.keepAwakeFractionRemaining {
                    MoodProgressBar(
                        progress: progress,
                        gradient: LinearGradient(
                            colors: [.orange, Color(red: 0.96, green: 0.68, blue: 0.16)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        height: 4
                    )
                }

                LabeledContent("Quick timer") {
                    HStack(spacing: 6) {
                        ForEach([15, 30, 60, 120, 300], id: \.self) { mins in
                            let seconds = TimeInterval(mins * 60)
                            let isActive = controller.manualKeepAwakePresetSeconds == seconds
                            if isActive {
                                Button(mins >= 60 ? "\(mins / 60)h" : "\(mins)m") {
                                    controller.startKeepAwake(for: seconds)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                            } else {
                                Button(mins >= 60 ? "\(mins / 60)h" : "\(mins)m") {
                                    controller.startKeepAwake(for: seconds)
                                }
                            }
                        }
                    }
                    .disabled(!controller.hasCompletedOnboarding)
                }

                LabeledContent("Custom duration") {
                    HStack(spacing: 10) {
                        Stepper("\(customHours) h", value: $customHours, in: 0...12)
                            .monospacedDigit()
                            .fixedSize()
                        Stepper("\(customMinutes) m", value: $customMinutes, in: 0...55, step: 5)
                            .monospacedDigit()
                            .fixedSize()
                        Button("Start") {
                            controller.startKeepAwake(for: customTotalSeconds)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!controller.hasCompletedOnboarding || customTotalSeconds <= 0)
                    }
                }
            } header: {
                Text("Manual Session")
            } footer: {
                Text("While Keep Awake is active, Blink holds your display awake without using the camera, then returns to Attention Aware when the timer finishes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: $controller.keepAwakePreventScreenLock) {
                    Text("Disable screen lock & screen saver")
                    Text("Periodically refreshes system idle activity so macOS won't start the screen saver or lock automatically.")
                }
                Toggle(isOn: $controller.keepAwakePreventSystemSleep) {
                    Text("Also prevent Mac system sleep")
                    Text("Keeps background downloads, builds, and servers running even if you lock the screen.")
                }
                Toggle(isOn: $controller.keepAwakeStopOnLowBattery) {
                    Text("Stop on low battery (below \(AttentionController.lowBatteryThreshold)%)")
                    Text("Safety cutoff to prevent draining your battery while unattended.")
                }
            } header: {
                Text("Behavior")
            }

            Section {
                Toggle(isOn: $controller.keepAwakeOnACPower) {
                    Text("While connected to power adapter")
                    Text("Automatically stay awake whenever your Mac is plugged in.")
                }
                Toggle(isOn: $controller.keepAwakeOnExternalDisplay) {
                    Text("While an external display is connected")
                    Text("Automatically stay awake whenever a second monitor is attached.")
                }

                ForEach(controller.keepAwakeTriggerApps) { app in
                    LabeledContent {
                        Button(role: .destructive) {
                            controller.removeTriggerApp(bundleID: app.bundleID)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove \(app.name)")
                    } label: {
                        HStack(spacing: 8) {
                            AppIconBadge(bundleID: app.bundleID)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name)
                                Text(app.bundleID)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                LabeledContent("While an app is running") {
                    HStack(spacing: 8) {
                        Menu("Add Running App…") {
                            let candidates = controller.runningTriggerCandidates
                            if candidates.isEmpty {
                                Text("No other running apps available")
                            } else {
                                ForEach(candidates) { app in
                                    Button(app.name) {
                                        controller.addTriggerApp(app)
                                    }
                                }
                            }
                        }
                        .fixedSize()

                        Button("Choose App…") {
                            controller.chooseTriggerApp()
                        }
                    }
                }
            } header: {
                Text("Smart Triggers")
            } footer: {
                Text("Smart triggers turn Keep Awake on automatically while any condition matches, with zero camera usage.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            controller.keepAwakeMonitor.refresh()
        }
    }

    private var sessionHeadline: String {
        switch controller.status {
        case .keepAwake(.indefinite):
            return "Keeping Awake (Indefinite)"
        case .keepAwake(.timed(let remaining)):
            return "Keeping Awake · \(AttentionController.formatCountdown(remaining)) left"
        case .keepAwake(.trigger(let reason)):
            return "Keeping Awake · \(reason)"
        default:
            return "Keep Awake Off"
        }
    }

    private var sessionSubheadline: String {
        if controller.isKeepAwakeActive {
            return controller.detailText ?? "Display sleep disabled. Camera stays off."
        }
        return "Disable display sleep and idle screen lock for a set time, indefinitely, or via triggers."
    }
}

private struct AppIconBadge: View {
    let bundleID: String

    var body: some View {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
    }
}

// MARK: - Detection

private struct DetectionTab: View {
    @Bindable var controller: AttentionController
    @State private var isTestingPose = false
    @State private var lastPoseReading: PoseTestReading?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(DetectionTarget.allCases) { target in
                        TargetCard(target: target, isSelected: controller.detectionTarget == target) {
                            controller.detectionTarget = target
                            lastPoseReading = nil
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("What to detect")
            }

            Section {
                HStack(spacing: 10) {
                    ForEach(DetectionMode.allCases) { mode in
                        ModeCard(mode: mode, isSelected: controller.detectionMode == mode) {
                            controller.detectionMode = mode
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("When to use the camera")
            }

            if controller.detectionMode == .beforeSleep {
                beforeSleepSection
            } else {
                continuousSections
            }

            Section {
                CameraPicker(controller: controller)

                if controller.detectionTarget == .attention {
                    Picker("Head-angle tolerance", selection: $controller.headPoseTolerance) {
                        ForEach(HeadPoseTolerance.allCases) { tolerance in
                            Text(tolerance.title).tag(tolerance)
                        }
                    }
                }

                LabeledContent {
                    HStack(spacing: 8) {
                        if let reading = lastPoseReading {
                            poseResultBadge(reading)
                        }
                        Button {
                            guard !isTestingPose else { return }
                            isTestingPose = true
                            Task {
                                lastPoseReading = await controller.runPoseTest()
                                isTestingPose = false
                            }
                        } label: {
                            if isTestingPose {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(controller.detectionTarget == .person ? "Test Detection" : "Test Pose")
                            }
                        }
                        .disabled(isTestingPose)
                    }
                } label: {
                    Text(controller.detectionTarget == .person ? "Quick presence check" : "Quick pose check")
                    Text(controller.detectionTarget == .person
                         ? "Takes a single discarded frame to verify lighting and person detection."
                         : "Takes a single discarded frame to verify lighting and head angle.")
                }
            } header: {
                Text("Camera & Sensitivity")
            } footer: {
                Text(controller.detectionTarget == .person
                     ? "Automatic follows the camera macOS prefers (external webcam or Continuity Camera). Person Present detects any face or upper body — no need to look at the screen."
                     : "Automatic follows the camera macOS prefers (external webcam or Continuity Camera). Raise head-angle tolerance to Wide if your webcam sits off to the side on a multi-monitor setup.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .disabled(!controller.isEnabled)
    }

    @ViewBuilder
    private func poseResultBadge(_ reading: PoseTestReading) -> some View {
        let angleNote: String = {
            if let yaw = reading.yawDegrees, let pitch = reading.pitchDegrees {
                return " (\(yaw)° / \(pitch)°)"
            }
            if let yaw = reading.yawDegrees {
                return " (\(yaw)°)"
            }
            return ""
        }()

        switch reading.outcome {
        case .facingScreen:
            Label("Looking\(angleNote)", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
        case .personPresent(let viaFace):
            Label(viaFace ? "Person detected" : "Person detected (body)", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
        case .lookingAway:
            Label("Turned away\(angleNote)", systemImage: "arrow.turn.up.right")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
        case .noFace:
            Label(
                controller.detectionTarget == .person ? "No person seen" : "No face seen",
                systemImage: controller.detectionTarget == .person ? "person.slash" : "eye.slash"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        case .tooDark:
            Label("Room too dark", systemImage: "moon.stars")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
        case .inUseByAnotherApp:
            Label("Camera in use", systemImage: "video.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.teal)
        case .notAuthorized:
            Label("Allow camera", systemImage: "video.slash")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
        case .unavailable(let reason):
            Text(reason)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private var beforeSleepSection: some View {
        Section {
            SecondsSlider(
                title: "Check before sleep",
                symbol: "timer",
                value: $controller.leadTime,
                range: AttentionController.leadTimeRange,
                step: 5
            )
            LabeledContent {
                Picker("", selection: $controller.sleepOverrideMinutes) {
                    Text("Match system (\(controller.systemSleepDescription))").tag(0)
                    ForEach(AttentionController.sleepOverrideChoices, id: \.self) { minutes in
                        Text("\(minutes) min").tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
            } label: {
                Label("Display sleep after", systemImage: "display")
            }
        } header: {
            Text("Timing")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(controller.detectionTarget == .person
                     ? "Blink waits, camera off, until about this long before your display would dim and sleep. It then checks one burst; if someone is visible it restarts the sleep timer. macOS dims the display a little before it sleeps, so raise this if the screen dims before the check."
                     : "Blink waits, camera off, until about this long before your display would dim and sleep. It then takes one frame; if you're looking at the screen it restarts the sleep timer. macOS dims the display a little before it sleeps, so raise this if the screen dims before the check.")
                if controller.sleepTimeoutIsAssumed {
                    Text("Couldn't read your Mac's display sleep setting, so Blink is assuming 2 minutes. Pick the real value above.")
                        .foregroundStyle(Color.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var continuousSections: some View {
        Section {
            HStack(spacing: 10) {
                ForEach(DetectionPreset.allCases) { preset in
                    PresetCard(preset: preset, isSelected: controller.activePreset == preset) {
                        controller.apply(preset)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Style")
        }

        Section {
            SecondsSlider(
                title: "Input idle threshold",
                symbol: "keyboard",
                value: $controller.idleThreshold,
                range: AttentionController.idleThresholdRange,
                step: 5
            )
            SecondsSlider(
                title: "Camera poll interval",
                symbol: "camera.aperture",
                value: $controller.pollInterval,
                range: AttentionController.pollIntervalRange,
                step: 1
            )
            SecondsSlider(
                title: controller.detectionTarget == .person ? "Away grace period" : "Look-away grace period",
                symbol: "moon.zzz",
                value: $controller.gracePeriod,
                range: AttentionController.gracePeriodRange,
                step: 1
            )
        } header: {
            Text(controller.activePreset == nil ? "Timing (Custom)" : "Timing")
        } footer: {
            Text(controller.detectionTarget == .person
                 ? "The camera stays off until there's been no input for the idle threshold. Then Blink checks once per poll interval, and the camera light flashes each time. Step away longer than the grace period and the display may sleep."
                 : "The camera stays off until there's been no input for the idle threshold. Then Blink takes one frame per poll interval, and the camera light flashes each time. Look away longer than the grace period and the display may sleep.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Battery

private struct BatteryTab: View {
    @Bindable var controller: AttentionController

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $controller.pauseOnBattery) {
                    Text("Disable on battery")
                    Text("Only run Blink while plugged in. It pauses whenever you unplug, at any charge level.")
                }
                Toggle(isOn: $controller.pauseOnLowPower) {
                    Text("Pause automatically to save battery")
                    Text("In Low Power Mode, or on battery below \(AttentionController.lowBatteryThreshold)%. Resumes when you plug in.")
                }
            }

            Section("Current power") {
                LabeledContent("Source") {
                    Label(controller.power.isOnBattery ? "Battery" : "Power adapter",
                          systemImage: controller.power.isOnBattery ? "battery.75" : "powerplug")
                }
                if let percent = controller.power.batteryPercent {
                    LabeledContent("Charge") {
                        HStack(spacing: 8) {
                            ProgressView(value: Double(percent), total: 100)
                                .tint(percent < AttentionController.lowBatteryThreshold ? Color.orange : Color.green)
                                .frame(width: 120)
                            Text("\(percent)%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("Low Power Mode", value: controller.power.isLowPowerMode ? "On" : "Off")
            }

            Section {
                Label {
                    Text("While you're typing, Blink uses no camera and holds no power assertion, so it draws effectively zero power.")
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "leaf.fill")
                        .foregroundStyle(Color.green)
                }
                .font(.callout)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Privacy

private struct PrivacyTab: View {
    let controller: AttentionController

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    switch controller.cameraAuthorization {
                    case .authorized:
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.green)
                    case .denied, .restricted:
                        Button("Open System Settings…") { controller.openCameraPrivacySettings() }
                    default:
                        Button("Allow…") { controller.requestCameraAccess() }
                    }
                } label: {
                    Text("Camera access")
                    if controller.needsCameraSettings {
                        Text("Turn on Blink under Privacy & Security › Camera.")
                    }
                }
            }

            Section("How your camera is used") {
                PrivacyRow(symbol: "cpu", text: "Faces and presence are detected on-device with Apple's Vision framework.")
                PrivacyRow(symbol: "externaldrive.badge.xmark", text: "Frames are never saved, recorded, or sent anywhere.")
                PrivacyRow(symbol: "timer", text: "The camera runs for under half a second per check, only when you're idle.")
                PrivacyRow(symbol: "lock.display", text: "No checks while your screen is locked or asleep.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct PrivacyRow: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Theme.teal)
        }
    }
}

// MARK: - About

private struct AboutTab: View {
    @Bindable var updater: AppUpdater
    var showWelcome: () -> Void
    var showUpdater: (Bool) -> Void

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    BlinkEyeMark(size: 72)
                    Text("Blink")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("Version \(version)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Attention-aware display sleep for your Mac.\nOn-device, private and ultra-low power.")
                        .multilineTextAlignment(.center)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("Software Updates") {
                LabeledContent {
                    if let release = updater.availableRelease {
                        Button("Update to v\(release.version)…") {
                            showUpdater(false)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Check for Updates…") {
                            showUpdater(true)
                        }
                    }
                } label: {
                    Text(updateStatusTitle)
                    Text(updateStatusSubtitle)
                }

                Toggle("Check for updates automatically", isOn: $updater.autoCheckEnabled)
            }

            Section {
                LabeledContent("Welcome guide") {
                    Button("Show Welcome Guide…", action: showWelcome)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var updateStatusTitle: String {
        switch updater.state {
        case .checking: return "Checking for updates…"
        case .available(let release): return "Blink \(release.version) available"
        case .downloading(_, let progress): return "Downloading update (\(Int((progress * 100).rounded()))%)…"
        case .verifying: return "Verifying update…"
        case .installing: return "Installing update…"
        case .upToDate: return "Blink is up to date"
        case .error: return "Update check failed"
        case .idle: return "GitHub Releases"
        }
    }

    private var updateStatusSubtitle: String {
        switch updater.state {
        case .error(let message):
            return message
        default:
            if let last = updater.lastCheckedAt {
                return "Last checked \(last.formatted(date: .abbreviated, time: .shortened))."
            }
            return "Checks GitHub for new versions and installs in place."
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
