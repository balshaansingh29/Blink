//
//  MenuBarMenu.swift
//  Blink
//
//  Native dropdown menu for the MenuBarExtra (.menu style).
//

import AppKit
import SwiftUI

struct MenuBarMenu: View {
    @Bindable var controller: AttentionController
    var updater: AppUpdater
    var showWelcome: () -> Void
    var showUpdater: (Bool) -> Void

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // Status (non-clickable items)
        Section {
            Text(controller.statusText)
            if let detail = controller.detailText {
                Text(detail)
            }
            if controller.hasCompletedOnboarding {
                Text(controller.todaySummary)
            }
        }

        Divider()

        if !controller.hasCompletedOnboarding {
            Button {
                showWelcome()
            } label: {
                Label("Finish Setting Up Blink…", systemImage: "sparkles")
            }
            Divider()
        }

        Toggle(isOn: $controller.isEnabled) {
            Label("Attention Aware", systemImage: "eye")
        }
        .keyboardShortcut("e")
        .disabled(!controller.hasCompletedOnboarding)

        if controller.isTemporarilyPaused {
            Button {
                controller.resume()
            } label: {
                Label("Resume Now", systemImage: "play.circle")
            }
        } else {
            Menu {
                Button("15 Minutes") { controller.pause(for: 15 * 60) }
                Button("1 Hour") { controller.pause(for: 60 * 60) }
                Button("3 Hours") { controller.pause(for: 3 * 60 * 60) }
            } label: {
                Label("Pause For", systemImage: "pause.circle")
            }
            .disabled(!controller.isEnabled || !controller.hasCompletedOnboarding)
        }

        Menu {
            ForEach(DetectionMode.allCases) { mode in
                Toggle(mode.title, isOn: Binding(
                    get: { controller.detectionMode == mode },
                    set: { _ in controller.detectionMode = mode }
                ))
            }
        } label: {
            Label("Check Mode", systemImage: "moon.zzz")
        }

        if controller.detectionMode == .continuous {
            Menu {
                ForEach(DetectionPreset.allCases) { preset in
                    Toggle(preset.title, isOn: Binding(
                        get: { controller.activePreset == preset },
                        set: { _ in controller.apply(preset) }
                    ))
                }
            } label: {
                Label("Detection Style", systemImage: "slider.horizontal.3")
            }
        }

        Menu {
            Toggle(isOn: Binding(
                get: { controller.selectedCameraID == AttentionController.automaticCamera },
                set: { _ in controller.selectedCameraID = AttentionController.automaticCamera }
            )) {
                Text(controller.cameraCatalog.preferredName.map { "Automatic (\($0))" } ?? "Automatic")
            }
            Divider()
            ForEach(controller.cameraCatalog.options) { option in
                Toggle(isOn: Binding(
                    get: { controller.selectedCameraID == option.id },
                    set: { _ in controller.selectedCameraID = option.id }
                )) {
                    Label(option.name, systemImage: option.symbol)
                }
            }
        } label: {
            Label("Camera", systemImage: "camera")
        }

        Toggle(isOn: $controller.pauseOnBattery) {
            Label("Disable on Battery", systemImage: "battery.50")
        }

        if controller.needsCameraSettings {
            Button {
                controller.openCameraPrivacySettings()
            } label: {
                Label("Grant Camera Access…", systemImage: "video.slash")
            }
        }

        Divider()

        if let release = updater.availableRelease {
            Button {
                showUpdater(false)
            } label: {
                Label("Update Available (v\(release.version))…", systemImage: "arrow.down.circle.fill")
            }
        }

        Button {
            // Menu bar–only apps must activate themselves first, otherwise the
            // Settings window opens behind other apps.
            NSApp.activate()
            openSettings()
        } label: {
            Label("Settings…", systemImage: "gearshape")
        }
        .keyboardShortcut(",")

        Button {
            showUpdater(true)
        } label: {
            Label("Check for Updates…", systemImage: "arrow.triangle.2.circlepath")
        }

        Button {
            showWelcome()
        } label: {
            Label("Welcome Guide", systemImage: "hand.wave")
        }

        Divider()

        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label("Quit Blink", systemImage: "power")
        }
        .keyboardShortcut("q")
    }
}
