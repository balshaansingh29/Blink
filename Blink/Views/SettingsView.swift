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
    var showWelcome: () -> Void
    var showUpdater: (Bool) -> Void

    var body: some View {
        TabView {
            GeneralTab(controller: controller, showWelcome: showWelcome)
                .frame(height: 470)
                .tabItem { Label("General", systemImage: "gearshape") }
            DetectionTab(controller: controller)
                .frame(height: 640)
                .tabItem { Label("Detection", systemImage: "eye") }
            BatteryTab(controller: controller)
                .frame(height: 470)
                .tabItem { Label("Battery", systemImage: "battery.75") }
            PrivacyTab(controller: controller)
                .frame(height: 440)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            AboutTab(updater: updater, showWelcome: showWelcome, showUpdater: showUpdater)
                .frame(height: 450)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 560)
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
                    Text("Keep the display awake while you're looking at it.")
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

// MARK: - Detection

private struct DetectionTab: View {
    @Bindable var controller: AttentionController

    var body: some View {
        Form {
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
            } header: {
                Text("Camera")
            } footer: {
                Text("Automatic follows the camera macOS prefers, so it switches to an external webcam or a nearby iPhone (Continuity Camera) when your MacBook lid is closed or angled away. Choose a specific camera to always use it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .disabled(!controller.isEnabled)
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
                Text("Blink waits, camera off, until about this long before your display would dim and sleep. It then takes one frame; if you're looking at the screen it restarts the sleep timer. macOS dims the display a little before it sleeps, so raise this if the screen dims before the check.")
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
                title: "Look-away grace period",
                symbol: "moon.zzz",
                value: $controller.gracePeriod,
                range: AttentionController.gracePeriodRange,
                step: 1
            )
        } header: {
            Text(controller.activePreset == nil ? "Timing (Custom)" : "Timing")
        } footer: {
            Text("The camera stays off until there's been no input for the idle threshold. Then Blink takes one frame per poll interval, and the camera light flashes each time. Look away longer than the grace period and the display may sleep.")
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
                PrivacyRow(symbol: "cpu", text: "Faces are detected on-device with Apple's Vision framework.")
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
