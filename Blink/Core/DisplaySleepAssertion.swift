//
//  DisplaySleepAssertion.swift
//  Blink
//
//  Two ways to keep the display on:
//   • acquire()/release(): hold a PreventUserIdleDisplaySleep assertion
//     (used by "Continuous" mode).
//   • declareUserActivity(): tell macOS "the user is here", which resets the
//     idle timer and wakes a dimmed display (used by "Before sleep" mode,
//     where nothing is held between checks).
//

import Foundation
import IOKit.pwr_mgt

@MainActor
final class DisplaySleepAssertion {
    /// Same value as `kIOPMAssertionTypePreventUserIdleDisplaySleep`.
    private static let assertionType = "PreventUserIdleDisplaySleep" as CFString
    private static let assertionName = "Blink: user is looking at the screen" as CFString
    private static let activityName = "Blink: user is looking at the screen (idle timer reset)" as CFString

    private var assertionID = IOPMAssertionID(0)
    private var activityAssertionID = IOPMAssertionID(0)
    private(set) var isHeld = false

    // MARK: Held assertion (Continuous mode)

    /// Creates the assertion if it isn't already held. Returns whether it is held afterwards.
    @discardableResult
    func acquire() -> Bool {
        if isHeld { return true }
        var newID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            Self.assertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            Self.assertionName,
            &newID
        )
        guard result == kIOReturnSuccess else { return false }
        assertionID = newID
        isHeld = true
        return true
    }

    /// Releases the assertion so macOS can dim and sleep the display normally.
    func release() {
        guard isHeld else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = IOPMAssertionID(0)
        isHeld = false
    }

    // MARK: Idle-timer reset (Before sleep mode)

    /// Declares user activity: restarts the display-sleep countdown and
    /// undims the display if it had started to dim. Holds nothing afterwards.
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
