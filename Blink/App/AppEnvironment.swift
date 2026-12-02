//
//  AppEnvironment.swift
//  Blink
//
//  App-wide objects, plus the onboarding window.
//

import AppKit
import SwiftUI

@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let controller = AttentionController()
    private var onboardingWindow: NSWindow?
    private var onboardingCloseObserver: NSObjectProtocol?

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

    private func onboardingWindowDidClose() {
        if let observer = onboardingCloseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        onboardingCloseObserver = nil
        onboardingWindow = nil
    }
}

/// Shows onboarding on first launch.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppEnvironment.shared.showOnboardingIfNeeded()
    }
}
