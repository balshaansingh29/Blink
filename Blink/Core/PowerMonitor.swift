//
//  PowerMonitor.swift
//  Blink
//
//  Battery & Low Power Mode safeguards (IOKit.ps + ProcessInfo).
//  Event-driven: no polling. IOKit posts a run-loop callback whenever a power
//  source changes (plug or unplug, charge-percentage step), and ProcessInfo posts
//  NSProcessInfoPowerStateDidChange when Low Power Mode is toggled.
//

import Foundation
import IOKit.ps

extension Notification.Name {
    static let blinkPowerSourceChanged = Notification.Name("BlinkPowerSourceChanged")
}

/// C callback for IOKit. It is a file-scope function so it isn't tied to the
/// main actor (a main-actor closure can't be used as a C function pointer).
private func blinkPowerSourceCallback(_ context: UnsafeMutableRawPointer?) {
    NotificationCenter.default.post(name: .blinkPowerSourceChanged, object: nil)
}

struct PowerState: Equatable, Sendable {
    var isLowPowerMode: Bool
    /// True when the Mac is drawing from its internal battery (not AC).
    var isOnBattery: Bool
    /// Internal battery charge 0–100, or nil on Macs without a battery.
    var batteryPercent: Int?
    var isCharging: Bool

    static func current() -> PowerState {
        var state = PowerState(
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isOnBattery: false,
            batteryPercent: nil,
            isCharging: false
        )

        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let listRef = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue()
        else { return state }
        let list = (listRef as NSArray) as [AnyObject]

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?
                .takeUnretainedValue() as? [String: Any]
            else { continue }

            // Only look at the Mac's own battery (ignore UPSes, Bluetooth devices, etc.).
            guard (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }

            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 {
                state.batteryPercent = Int((Double(current) / Double(max) * 100).rounded())
            }
            state.isOnBattery = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue
            state.isCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false
        }
        return state
    }

    var summary: String {
        var parts: [String] = []
        if let percent = batteryPercent {
            if isOnBattery {
                parts.append("Battery \(percent)%")
            } else {
                parts.append(isCharging ? "AC power, charging (\(percent)%)" : "AC power (\(percent)%)")
            }
        } else {
            parts.append("AC power")
        }
        if isLowPowerMode { parts.append("Low Power Mode on") }
        return parts.joined(separator: " · ")
    }
}

@MainActor
final class PowerMonitor {
    private(set) var state = PowerState.current()
    var onChange: (@MainActor (PowerState) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var observers: [NSObjectProtocol] = []

    init() {
        // IOKit calls this C callback on the main run loop; it just re-posts a notification.
        if let source = IOPSNotificationCreateRunLoopSource(blinkPowerSourceCallback, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }

        let names: [Notification.Name] = [.NSProcessInfoPowerStateDidChange, .blinkPowerSourceChanged]
        for name in names {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
            observers.append(token)
        }
    }

    func refresh() {
        let newState = PowerState.current()
        guard newState != state else { return }
        state = newState
        onChange?(newState)
    }
}
