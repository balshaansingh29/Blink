//
//  InputIdleMonitor.swift
//  Blink
//
//  Step A: system-wide input idle time via CoreGraphics. This is a cheap
//  read of a counter kept by the window server and needs no special permission.
//

import CoreGraphics
import Foundation

enum InputIdleMonitor {
    /// Seconds since the last keyboard, mouse, trackpad or scroll event in the
    /// current login session.
    ///
    /// We take the minimum over the event types that mean "a person is at the
    /// keyboard/trackpad". This is more reliable than querying `.null`, which
    /// some macOS versions don't update for every input kind.
    static func secondsSinceLastInput() -> TimeInterval {
        let eventTypes: [CGEventType] = [
            .keyDown,
            .flagsChanged,
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .scrollWheel,
        ]
        var idle = TimeInterval.greatestFiniteMagnitude
        for type in eventTypes {
            let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            idle = min(idle, seconds)
        }
        return idle
    }
}

enum SessionState {
    /// True while the login window / lock screen is up.
    static func isScreenLocked() -> Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (info["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// True once macOS has put the main display to sleep.
    static func isMainDisplayAsleep() -> Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }
}
