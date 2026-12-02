//
//  BlinkApp.swift
//  Blink
//
//  Menu bar–only app (LSUIElement = YES in Config/Info.plist, so no Dock icon).
//  The menu bar icon and dropdown menu are managed by StatusBarController via
//  AppKit NSStatusItem for full compatibility with menu bar managers.
//

import SwiftUI

@main
struct BlinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var environment: AppEnvironment { .shared }

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    environment.showSettings()
                }
                .keyboardShortcut(",")
            }
        }
    }
}
