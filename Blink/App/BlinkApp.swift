//
//  BlinkApp.swift
//  Blink
//
//  Menu bar–only app (LSUIElement = YES in Config/Info.plist, so no Dock icon):
//  a native dropdown menu in the menu bar, a tabbed Settings window, and a
//  first-launch onboarding window.
//

import SwiftUI

@main
struct BlinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var environment: AppEnvironment { .shared }

    var body: some Scene {
        MenuBarExtra {
            MenuBarMenu(
                controller: environment.controller,
                updater: environment.updater,
                showWelcome: { environment.showOnboarding() },
                showUpdater: { checkNow in environment.showUpdater(checkNow: checkNow) }
            )
        } label: {
            Image(systemName: environment.controller.menuBarSymbol)
                .accessibilityLabel("Blink")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(
                controller: environment.controller,
                updater: environment.updater,
                showWelcome: { environment.showOnboarding() },
                showUpdater: { checkNow in environment.showUpdater(checkNow: checkNow) }
            )
        }
        .windowResizability(.contentSize)
    }
}
