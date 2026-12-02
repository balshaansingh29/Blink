//
//  AppEnvironment.swift
//  Blink
//
//  App-wide objects, plus the onboarding and software update windows.
//

import AppKit
import SwiftUI

@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let controller = AttentionController()
    let updater = AppUpdater()

    private var onboardingWindow: NSWindow?
    private var onboardingCloseObserver: NSObjectProtocol?
    private var updateWindow: NSWindow?
    private var updateCloseObserver: NSObjectProtocol?

    private init() {
        updater.onAutomaticUpdateFound = { [weak self] _ in
            self?.showUpdater()
        }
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

/// Shows onboarding on first launch and starts periodic update checks.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = AppEnvironment.shared
        env.showOnboardingIfNeeded()
        env.updater.startAutomaticChecks {
            AppEnvironment.shared.controller.hasCompletedOnboarding
        }
    }
}
