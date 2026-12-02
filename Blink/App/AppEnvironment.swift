//
//  AppEnvironment.swift
//  Blink
//
//  App-wide objects, plus the Settings, onboarding, and software update windows.
//

import AppKit
import Observation
import SwiftUI

enum SettingsTab: String, Hashable {
    case general
    case keepAwake
    case detection
    case battery
    case privacy
    case about
}

@MainActor
@Observable
final class AppEnvironment {
    static let shared = AppEnvironment()

    let controller = AttentionController()
    let updater = AppUpdater()
    var selectedSettingsTab: SettingsTab = .general

    @ObservationIgnored private var statusBarController: StatusBarController?
    @ObservationIgnored private var notchMascotController: NotchMascotController?
    @ObservationIgnored private var settingsWindow: NSWindow?
    @ObservationIgnored private var settingsCloseObserver: NSObjectProtocol?
    @ObservationIgnored private var onboardingWindow: NSWindow?
    @ObservationIgnored private var onboardingCloseObserver: NSObjectProtocol?
    @ObservationIgnored private var updateWindow: NSWindow?
    @ObservationIgnored private var updateCloseObserver: NSObjectProtocol?

    private init() {
        updater.onAutomaticUpdateFound = { [weak self] _ in
            self?.showUpdater()
        }
    }

    func installStatusBar() {
        if statusBarController == nil {
            statusBarController = StatusBarController(
                controller: controller,
                updater: updater,
                openSettings: { [weak self] tab in
                    self?.showSettings(tab: tab)
                },
                showWelcome: { [weak self] in
                    self?.showOnboarding()
                },
                showUpdater: { [weak self] checkNow in
                    self?.showUpdater(checkNow: checkNow)
                }
            )
        }
        statusBarController?.install()

        if notchMascotController == nil {
            notchMascotController = NotchMascotController(controller: controller)
        }
        notchMascotController?.start()
    }

    func showSettings(tab: SettingsTab? = nil) {
        if let tab {
            selectedSettingsTab = tab
        }
        NSApp.activate()
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            controller: controller,
            updater: updater,
            environment: self,
            showWelcome: { [weak self] in self?.showOnboarding() },
            showUpdater: { [weak self] checkNow in self?.showUpdater(checkNow: checkNow) }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]

        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = "Blink Settings"
        window.isReleasedWhenClosed = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()

        settingsCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settingsWindowDidClose()
            }
        }

        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func showOnboardingIfNeeded() {
        if !controller.hasCompletedOnboarding { showOnboarding() }
    }

    func showOnboarding() {
        NSApp.activate()
        if let window = onboardingWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = OnboardingView(controller: controller) { [weak self] in
            self?.onboardingWindow?.close()
        }
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]

        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Welcome to Blink"
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()

        onboardingCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onboardingWindowDidClose()
            }
        }

        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func showUpdater(checkNow: Bool = false) {
        NSApp.activate()
        if let window = updateWindow {
            window.makeKeyAndOrderFront(nil)
        } else {
            let rootView = UpdateView(updater: updater) { [weak self] in
                self?.updateWindow?.close()
            }
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = [.preferredContentSize]

            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable]
            window.title = "Software Update"
            window.isReleasedWhenClosed = false
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
            window.center()

            updateCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateWindowDidClose()
                }
            }

            updateWindow = window
            window.makeKeyAndOrderFront(nil)
        }

        if checkNow, !updater.state.isBusy {
            Task { [weak self] in
                await self?.updater.checkForUpdates(userInitiated: true)
            }
        }
    }

    private func settingsWindowDidClose() {
        if let observer = settingsCloseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        settingsCloseObserver = nil
        settingsWindow = nil
    }

    private func onboardingWindowDidClose() {
        if let observer = onboardingCloseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        onboardingCloseObserver = nil
        onboardingWindow = nil
    }

    private func updateWindowDidClose() {
        if let observer = updateCloseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        updateCloseObserver = nil
        updateWindow = nil
    }
}

/// Installs the native status bar item, notch mascot overlay, shows onboarding on
/// first launch, and starts periodic update checks.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = AppEnvironment.shared
        env.installStatusBar()
        env.showOnboardingIfNeeded()
        env.updater.startAutomaticChecks {
            AppEnvironment.shared.controller.hasCompletedOnboarding
        }
    }
}
