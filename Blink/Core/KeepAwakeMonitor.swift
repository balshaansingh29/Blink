//
//  KeepAwakeMonitor.swift
//  Blink
//
//  Event-driven monitor for Amphetamine-style Keep Awake triggers:
//  running applications and connected external displays.
//

import AppKit
import Foundation

struct TriggerApp: Codable, Equatable, Hashable, Identifiable, Sendable {
    let bundleID: String
    let name: String

    var id: String { bundleID }
}

@MainActor
final class KeepAwakeEnvironmentMonitor {
    private(set) var hasExternalDisplay: Bool
    private(set) var runningApps: [TriggerApp]

    var onChange: (@MainActor () -> Void)?

    private var observers: [NSObjectProtocol] = []
    private let selfBundleID = Bundle.main.bundleIdentifier

    init() {
        hasExternalDisplay = NSScreen.screens.count > 1
        runningApps = Self.snapshotRunningApps(excluding: Bundle.main.bundleIdentifier)

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshApps()
                }
            }
            observers.append(token)
        }

        let screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshScreens()
            }
        }
        observers.append(screenToken)
    }

    func refresh() {
        let newExternal = NSScreen.screens.count > 1
        let newApps = Self.snapshotRunningApps(excluding: selfBundleID)
        guard newExternal != hasExternalDisplay || newApps != runningApps else { return }
        hasExternalDisplay = newExternal
        runningApps = newApps
        onChange?()
    }

    func matchingApp(for configuredApps: [TriggerApp]) -> TriggerApp? {
        guard !configuredApps.isEmpty else { return nil }
        let runningIDs = Set(runningApps.map(\.bundleID))
        return configuredApps.first { runningIDs.contains($0.bundleID) }
    }

    private func refreshApps() {
        let newApps = Self.snapshotRunningApps(excluding: selfBundleID)
        guard newApps != runningApps else { return }
        runningApps = newApps
        onChange?()
    }

    private func refreshScreens() {
        let newExternal = NSScreen.screens.count > 1
        guard newExternal != hasExternalDisplay else { return }
        hasExternalDisplay = newExternal
        onChange?()
    }

    private static func snapshotRunningApps(excluding selfBundleID: String?) -> [TriggerApp] {
        var seen = Set<String>()
        var result: [TriggerApp] = []
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  bundleID != selfBundleID,
                  seen.insert(bundleID).inserted
            else { continue }
            let name = app.localizedName ?? bundleID
            result.append(TriggerApp(bundleID: bundleID, name: name))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
