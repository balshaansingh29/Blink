//
//  DisplaySleepAssertion.swift
//  Blink
//
//  Ways to keep the Mac and display awake:
//   • acquire()/release(): hold a PreventUserIdleDisplaySleep assertion
//     (used by "Continuous" mode and "Keep Awake" sessions).
//   • acquireSystem()/releaseSystem(): hold a PreventUserIdleSystemSleep
//     assertion (optional in "Keep Awake" sessions).
//   • declareUserActivity(): tell macOS "the user is here", which resets the
//     idle timer, undims the display, and prevents idle screen saver / lock.
//

import Foundation
import IOKit.pwr_mgt

@MainActor
final class DisplaySleepAssertion {
    /// Same value as `kIOPMAssertionTypePreventUserIdleDisplaySleep`.
    private static let displayAssertionType = "PreventUserIdleDisplaySleep" as CFString
    /// Same value as `kIOPMAssertionTypePreventUserIdleSystemSleep`.
    private static let systemAssertionType = "PreventUserIdleSystemSleep" as CFString

    private static let displayAssertionName = "Blink: keeping display awake" as CFString
    private static let systemAssertionName = "Blink: keeping system awake" as CFString
    private static let activityName = "Blink: keeping session active (idle timer reset)" as CFString

    private var displayAssertionID = IOPMAssertionID(0)
    private var systemAssertionID = IOPMAssertionID(0)
    private var activityAssertionID = IOPMAssertionID(0)

    private(set) var isHeld = false
    private(set) var isSystemHeld = false

    // MARK: Display sleep assertion

    /// Creates the display-sleep assertion if it isn't already held.
    @discardableResult
    func acquire() -> Bool {
        if isHeld { return true }
        var newID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            Self.displayAssertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            Self.displayAssertionName,
            &newID
        )
        guard result == kIOReturnSuccess else { return false }
        displayAssertionID = newID
        isHeld = true
        return true
    }

    /// Releases the display-sleep assertion so macOS can dim and sleep the display normally.
    func release() {
        guard isHeld else { return }
        IOPMAssertionRelease(displayAssertionID)
        displayAssertionID = IOPMAssertionID(0)
        isHeld = false
    }

    // MARK: System sleep assertion

    /// Prevents the Mac itself from going to idle sleep (even if the display dims/locks).
    @discardableResult
    func acquireSystem() -> Bool {
        if isSystemHeld { return true }
        var newID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            Self.systemAssertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            Self.systemAssertionName,
            &newID
        )
        guard result == kIOReturnSuccess else { return false }
        systemAssertionID = newID
        isSystemHeld = true
        return true
    }

    /// Releases the system-sleep assertion.
    func releaseSystem() {
        guard isSystemHeld else { return }
        IOPMAssertionRelease(systemAssertionID)
        systemAssertionID = IOPMAssertionID(0)
        isSystemHeld = false
    }

    /// Releases all held assertions.
    func releaseAll() {
        release()
        releaseSystem()
    }

    // MARK: Idle-timer reset

    /// Declares user activity: restarts the display-sleep and idle-lock
    /// countdown and undims the display if it had started to dim.
    @discardableResult
    func declareUserActivity() -> Bool {
        var id = activityAssertionID
        let result = IOPMAssertionDeclareUserActivity(
            Self.activityName,
            kIOPMUserActiveLocal,
            &id
        )
        guard result == kIOReturnSuccess else { return false }
        activityAssertionID = id
        return true
    }

    // MARK: Other apps

    /// True if any app (a video player, a presentation, …) is already
    /// keeping the display awake. Only meaningful while Blink itself holds no
    /// assertion, which is the case in "Before sleep" mode.
    static func isDisplayHeldAwakeByAnyone() -> Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&unmanaged) == kIOReturnSuccess,
              let status = unmanaged?.takeRetainedValue() as? [String: Any]
        else { return false }
        let count = (status["PreventUserIdleDisplaySleep"] as? Int) ?? 0
        return count > 0
    }
}
