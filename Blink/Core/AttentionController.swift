//
//  AttentionController.swift
//  Blink
//
//  The ultra-low-power state machine. All UI-facing state lives here on the main actor.
//
//      ┌────────────┐ idle < threshold  ┌──────────────────────────────┐
//      │ User Active│◀──────────────────┤ any state (not paused)       │
//      │ camera OFF │                   └──────────────────────────────┘
//      │ no assert. │
//      └─────┬──────┘ idle ≥ threshold
//            ▼
//      ┌────────────┐ every pollInterval: 1 frame → Vision
//      │  Polling   │──── confirmed ────▶ hold IOPMAssertion ("Attention Confirmed")
//      │ (duty-cyc.)│──── missed ───────▶ if holding: start grace timer;
//      └────────────┘                       grace expired → release assertion
//
//  Modes & Keep Awake:
//   • Before sleep (default): the camera stays off until shortly before macOS
//     would dim and sleep the display. One frame is taken; if the user is
//     looking (or present), the system idle timer is reset (IOPMAssertionDeclareUserActivity),
//     so the camera light flashes about once per sleep timeout.
//   • Continuous: the duty-cycled loop above, which holds an assertion.
//   • Keep Awake (Caffeine / Amphetamine mode): manually for a set duration /
//     indefinitely, or automatically via triggers (AC power, external display,
//     or running apps). Holds display (and optionally system) sleep assertions
//     and periodically resets idle activity to disable screen lock / screen saver,
//     with the camera completely off.
//

import AppKit
import AVFoundation
import Foundation
import Observation
import ServiceManagement
import UniformTypeIdentifiers

enum PauseReason: Equatable {
    case setup
    case manual
    case timed(until: Date)
    case onBattery
    case lowPowerMode
    case lowBattery(percent: Int)
    case cameraDenied
    case cameraRestricted
}

enum KeepAwakeSession: Equatable {
    case indefinite
    case timed(until: Date, totalDuration: TimeInterval)
}

enum KeepAwakeStatus: Equatable {
    case indefinite
    case timed(remaining: Int)
    case trigger(String)
}

enum MonitorStatus: Equatable {
    case starting
    case paused(PauseReason)
    case keepAwake(KeepAwakeStatus)
    case userActive
    case idleMonitoring
    case polling
    case attentionConfirmed
    case gracePeriod(remaining: Int)
    case noAttention
    case tooDark
    case cameraInUse
    case displayAsleep
    case screenLocked
    case cameraUnavailable(String)
    /// "Before sleep" mode: waiting for the pre-sleep window.
    case watching(checkIn: Int)
    case sleepSettingOff
    case heldByOtherApp

    /// Coarse identity that omits 1-second timer countdown changes so card-wide
    /// structural spring animations don't re-run on every countdown tick.
    var animationCategory: String {
        switch self {
        case .starting: return "starting"
        case .paused(let reason):
            switch reason {
            case .setup: return "paused.setup"
            case .manual: return "paused.manual"
            case .timed: return "paused.timed"
            case .onBattery: return "paused.onBattery"
            case .lowPowerMode: return "paused.lowPower"
            case .lowBattery: return "paused.lowBattery"
            case .cameraDenied: return "paused.cameraDenied"
            case .cameraRestricted: return "paused.cameraRestricted"
            }
        case .keepAwake(.indefinite): return "keepAwake.indefinite"
        case .keepAwake(.timed): return "keepAwake.timed"
        case .keepAwake(.trigger(let reason)): return "keepAwake.trigger.\(reason)"
        case .userActive: return "userActive"
        case .idleMonitoring: return "idleMonitoring"
        case .polling: return "polling"
        case .attentionConfirmed: return "attentionConfirmed"
        case .gracePeriod: return "gracePeriod"
        case .noAttention: return "noAttention"
        case .tooDark: return "tooDark"
        case .cameraInUse: return "cameraInUse"
        case .displayAsleep: return "displayAsleep"
        case .screenLocked: return "screenLocked"
        case .cameraUnavailable: return "cameraUnavailable"
        case .watching: return "watching"
        case .sleepSettingOff: return "sleepSettingOff"
        case .heldByOtherApp: return "heldByOtherApp"
        }
    }
}

/// Broad category of the current status, used for colour and iconography.
enum StatusKind {
    case holding      // display is being kept awake
    case monitoring   // running, camera mostly off
    case paused
    case warning
}

enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    case dynamic, eye, cup

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dynamic: return "Dynamic (Eye / Cup)"
        case .eye: return "Always Eye"
        case .cup: return "Always Cup"
        }
    }
}

enum MascotMood: Equatable, Sendable {
    case peekingCheck
    case happyConfirmed
    case noAttention
    case tooDark
    case caffeinated(String?)
    case sleepyZzz
    case curiousPeek
    case waving

    var title: String {
        switch self {
        case .peekingCheck: return "Peeking…"
        case .happyConfirmed: return "Gotcha!"
        case .noAttention: return "Hello?"
        case .tooDark: return "Too dark"
        case .caffeinated(let badge): return badge.map { "Wired · \($0)" } ?? "Caffeinated!"
        case .sleepyZzz: return "Zzz…"
        case .curiousPeek: return "Watching"
        case .waving: return "Hey there!"
        }
    }

    /// True for unprompted idle/paused moods not tied to a camera peek or Keep Awake.
    var isAmbientOnly: Bool {
        switch self {
        case .sleepyZzz, .curiousPeek, .waving:
            return true
        case .peekingCheck, .happyConfirmed, .noAttention, .tooDark, .caffeinated:
            return false
        }
    }
}

enum MascotCharacter: String, CaseIterable, Identifiable, Sendable {
    case blinky
    case mochi
    case pip
    case boba
    case astro

    var id: String { rawValue }

    var name: String {
        switch self {
        case .blinky: return "Blinky"
        case .mochi: return "Mochi"
        case .pip: return "Pip"
        case .boba: return "Boba"
        case .astro: return "Astro"
        }
    }

    var tagline: String {
        switch self {
        case .blinky: return "Notch Bot"
        case .mochi: return "Notch Cat"
        case .pip: return "Night Owl"
        case .boba: return "Cozy Ghost"
        case .astro: return "Pixel Visor"
        }
    }

    var accentPreviewColor: String {
        switch self {
        case .blinky: return "teal"
        case .mochi: return "pink"
        case .pip: return "amber"
        case .boba: return "mint"
        case .astro: return "indigo"
        }
    }
}

struct MascotCue: Equatable, Sendable {
    let id: UUID
    let character: MascotCharacter
    let mood: MascotMood
    let duration: TimeInterval
    let isPreview: Bool

    init(
        character: MascotCharacter,
        mood: MascotMood,
        duration: TimeInterval = 2.2,
        isPreview: Bool = false
    ) {
        self.id = UUID()
        self.character = character
        self.mood = mood
        self.duration = duration
        self.isPreview = isPreview
    }
}

enum HeadPoseTolerance: String, CaseIterable, Identifiable {
    case strict, standard, wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: return "Strict (±25°)"
        case .standard: return "Standard (±37°)"
        case .wide: return "Wide (±49°)"
        }
    }

    var shortTitle: String {
        switch self {
        case .strict: return "Strict"
        case .standard: return "Standard"
        case .wide: return "Wide"
        }
    }

    var maxYaw: Double {
        switch self {
        case .strict: return 0.44
        case .standard: return CameraSampler.maxYaw
        case .wide: return 0.86
        }
    }

    var maxPitch: Double {
        switch self {
        case .strict: return 0.52
        case .standard: return CameraSampler.maxPitch
        case .wide: return 0.95
        }
    }
}

/// One-tap timing presets shown in onboarding and Settings.
enum DetectionPreset: String, CaseIterable, Identifiable {
    case relaxed, balanced, responsive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed: return "Relaxed"
        case .balanced: return "Balanced"
        case .responsive: return "Responsive"
        }
    }

    var subtitle: String {
        switch self {
        case .relaxed: return "Fewest camera checks, longest battery life"
        case .balanced: return "Recommended for most people"
        case .responsive: return "Reacts quickly when you look away"
        }
    }

    var symbol: String {
        switch self {
        case .relaxed: return "leaf"
        case .balanced: return "scale.3d"
        case .responsive: return "bolt"
        }
    }

    /// (idle threshold, poll interval, grace period) in seconds.
    var values: (idle: Double, poll: Double, grace: Double) {
        switch self {
        case .relaxed: return (30, 6, 12)
        case .balanced: return (20, 4, 8)
        case .responsive: return (10, 3, 5)
        }
    }
}

/// When Blink is allowed to use the camera.
enum DetectionMode: String, CaseIterable, Identifiable {
    case beforeSleep, continuous

    var id: String { rawValue }

    var title: String {
        switch self {
        case .beforeSleep: return "Before sleep"
        case .continuous: return "Continuous"
        }
    }

    var subtitle: String {
        switch self {
        case .beforeSleep: return "One check just before your display would sleep. The camera light flashes only every few minutes."
        case .continuous: return "A check every few seconds once you're idle. Reacts faster, but the camera light blinks often."
        }
    }

    var symbol: String {
        switch self {
        case .beforeSleep: return "moon.zzz"
        case .continuous: return "waveform.path.ecg"
        }
    }

    var badge: String? {
        self == .beforeSleep ? "Recommended" : nil
    }
}

@MainActor
@Observable
final class AttentionController {
    // MARK: Constants

    static let lowBatteryThreshold = 20
    /// How often input idle time is checked while the user is active (Step A).
    static let inputCheckInterval: TimeInterval = 2
    /// How often to re-check while paused or while the display is asleep.
    static let pausedCheckInterval: TimeInterval = 5
    /// How often Keep Awake refreshes user activity to prevent screen saver / idle lock.
    static let keepAwakeActivityInterval: TimeInterval = 45
    /// Default Smart Trigger snooze duration from the menu.
    static let triggerSnoozeDuration: TimeInterval = 60 * 60

    static let idleThresholdRange: ClosedRange<Double> = 5...120
    static let pollIntervalRange: ClosedRange<Double> = 2...15
    static let gracePeriodRange: ClosedRange<Double> = 2...30
    static let leadTimeRange: ClosedRange<Double> = 15...90
    static let sleepOverrideChoices = [1, 2, 3, 5, 10, 15, 20, 30]

    static let automaticCamera = "auto"
    /// Input within this many seconds counts as "the user is here" in Before-sleep mode.
    static let activeWindow: TimeInterval = 10
    /// Used when the system's display-sleep setting can't be read: err on the short side.
    static let assumedSleepSeconds: TimeInterval = 120
    static let sleepSettingRefreshInterval: TimeInterval = 300
    static let maxWindowChecks = 2
    /// Longest the loop sleeps while waiting for the pre-sleep window.
    static let watchPollCap: TimeInterval = 30

    private enum Keys {
        static let enabled = "enabled"
        static let idleThreshold = "idleThreshold"
        static let pollInterval = "pollInterval"
        static let gracePeriod = "gracePeriod"
        static let pauseOnLowPower = "pauseOnLowPower"
        static let pauseOnBattery = "pauseOnBattery"
        static let onboardingComplete = "onboardingComplete"
        static let detectionMode = "detectionMode"
        static let detectionTarget = "detectionTarget"
        static let leadTime = "leadTime"
        static let selectedCamera = "selectedCamera"
        static let sleepOverrideMinutes = "sleepOverrideMinutes"
        static let headPoseTolerance = "headPoseTolerance"

        // Menu bar UI preferences
        static let menuBarIconStyle = "ui.menuBarIconStyle"
        static let showMenuBarCountdown = "ui.showMenuBarCountdown"
        static let rightClickTogglesKeepAwake = "ui.rightClickTogglesKeepAwake"
        static let showNotchMascot = "ui.showNotchMascot"
        static let mascotOnlyWhenPeekingOrCaffeinated = "ui.mascotOnlyWhenPeekingOrCaffeinated"
        static let selectedMascot = "ui.selectedMascot"

        // Daily stats persistence
        static let statsDayTimestamp = "stats.dayTimestamp"
        static let statsChecksToday = "stats.checksToday"
        static let statsHeldSecondsToday = "stats.heldSecondsToday"

        // Keep Awake (Caffeine / Amphetamine)
        static let keepAwakePreventScreenLock = "keepAwake.preventScreenLock"
        static let keepAwakePreventSystemSleep = "keepAwake.preventSystemSleep"
        static let keepAwakeStopOnLowBattery = "keepAwake.stopOnLowBattery"
        static let keepAwakeOnACPower = "keepAwake.onACPower"
        static let keepAwakeOnExternalDisplay = "keepAwake.onExternalDisplay"
        static let keepAwakeTriggerApps = "keepAwake.triggerApps"
    }

    // MARK: Settings (persisted)

    var isEnabled: Bool {
        didSet {
            persist(isEnabled, Keys.enabled)
            if isEnabled { pausedUntil = nil }
            settingsChanged()
        }
    }

    /// Seconds of no keyboard or mouse input before the camera is used at all.
    var idleThreshold: Double {
        didSet { persist(idleThreshold, Keys.idleThreshold); settingsChanged() }
    }

    /// Seconds between single-frame camera checks once the user is idle.
    var pollInterval: Double {
        didSet { persist(pollInterval, Keys.pollInterval); settingsChanged() }
    }

    /// Seconds of continuous "no attention" before the display may sleep.
    var gracePeriod: Double {
        didSet { persist(gracePeriod, Keys.gracePeriod); settingsChanged() }
    }

    var pauseOnLowPower: Bool {
        didSet { persist(pauseOnLowPower, Keys.pauseOnLowPower); settingsChanged() }
    }

    /// Pause whenever the Mac is running on battery, at any charge level.
    var pauseOnBattery: Bool {
        didSet { persist(pauseOnBattery, Keys.pauseOnBattery); settingsChanged() }
    }

    var detectionMode: DetectionMode {
        didSet {
            persist(detectionMode.rawValue, Keys.detectionMode)
            releaseHold()
            resetSleepWindow()
            lastPollAt = nil
            settingsChanged()
        }
    }

    /// What Vision detects during a check (looking at screen vs. any person present).
    var detectionTarget: DetectionTarget {
        didSet {
            persist(detectionTarget.rawValue, Keys.detectionTarget)
            lastCheckSummary = nil
            lastPollAt = nil
            settingsChanged()
        }
    }

    /// Before-sleep mode: seconds before the display would sleep to take the first check.
    var leadTime: Double {
        didSet { persist(leadTime, Keys.leadTime); settingsChanged() }
    }

    /// `AVCaptureDevice.uniqueID`, or `automaticCamera`.
    var selectedCameraID: String {
        didSet { persist(selectedCameraID, Keys.selectedCamera) }
    }

    /// Display-sleep minutes to assume instead of the system's setting. 0 = match the system.
    var sleepOverrideMinutes: Int {
        didSet { persist(sleepOverrideMinutes, Keys.sleepOverrideMinutes); settingsChanged() }
    }

    /// Allowed yaw/pitch head angle tolerance for confirming attention.
    var headPoseTolerance: HeadPoseTolerance {
        didSet { persist(headPoseTolerance.rawValue, Keys.headPoseTolerance) }
    }

    // MARK: Menu Bar Preferences (persisted)

    var menuBarIconStyle: MenuBarIconStyle {
        didSet { persist(menuBarIconStyle.rawValue, Keys.menuBarIconStyle) }
    }

    var showMenuBarCountdown: Bool {
        didSet { persist(showMenuBarCountdown, Keys.showMenuBarCountdown) }
    }

    var rightClickTogglesKeepAwake: Bool {
        didSet { persist(rightClickTogglesKeepAwake, Keys.rightClickTogglesKeepAwake) }
    }

    var showNotchMascot: Bool {
        didSet {
            persist(showNotchMascot, Keys.showNotchMascot)
            if !showNotchMascot { mascotCue = nil }
        }
    }

    var mascotOnlyWhenPeekingOrCaffeinated: Bool {
        didSet {
            persist(mascotOnlyWhenPeekingOrCaffeinated, Keys.mascotOnlyWhenPeekingOrCaffeinated)
            if mascotOnlyWhenPeekingOrCaffeinated,
               let cue = mascotCue,
               !cue.isPreview,
               cue.mood.isAmbientOnly {
                mascotCue = nil
            }
        }
    }

    var selectedMascot: MascotCharacter {
        didSet {
            persist(selectedMascot.rawValue, Keys.selectedMascot)
        }
    }

    // MARK: Keep Awake Settings (persisted)

    /// Periodically declare user activity during Keep Awake so screen saver / idle lock don't engage.
    var keepAwakePreventScreenLock: Bool {
        didSet {
            persist(keepAwakePreventScreenLock, Keys.keepAwakePreventScreenLock)
            lastKeepAwakeActivityAt = nil
            settingsChanged()
        }
    }

    /// Also hold a PreventUserIdleSystemSleep assertion during Keep Awake sessions.
    var keepAwakePreventSystemSleep: Bool {
        didSet {
            persist(keepAwakePreventSystemSleep, Keys.keepAwakePreventSystemSleep)
            settingsChanged()
        }
    }

    /// Automatically end Keep Awake if battery drops below `lowBatteryThreshold`.
    var keepAwakeStopOnLowBattery: Bool {
        didSet {
            persist(keepAwakeStopOnLowBattery, Keys.keepAwakeStopOnLowBattery)
            settingsChanged()
        }
    }

    /// Smart trigger: stay awake automatically whenever the Mac is on AC power.
    var keepAwakeOnACPower: Bool {
        didSet {
            persist(keepAwakeOnACPower, Keys.keepAwakeOnACPower)
            settingsChanged()
        }
    }

    /// Smart trigger: stay awake automatically whenever an external monitor is connected.
    var keepAwakeOnExternalDisplay: Bool {
        didSet {
            persist(keepAwakeOnExternalDisplay, Keys.keepAwakeOnExternalDisplay)
            settingsChanged()
        }
    }

    /// Smart trigger: stay awake automatically whenever any of these apps are running.
    var keepAwakeTriggerApps: [TriggerApp] {
        didSet {
            if let encoded = try? JSONEncoder().encode(keepAwakeTriggerApps) {
                persist(encoded, Keys.keepAwakeTriggerApps)
            }
            settingsChanged()
        }
    }

    /// Monitoring (and the camera permission prompt) waits until onboarding is done.
    private(set) var hasCompletedOnboarding: Bool

    // MARK: Observable runtime state

    private(set) var status: MonitorStatus = .starting
    private(set) var isHoldingDisplayAwake = false
    private(set) var cameraAuthorization: AVAuthorizationStatus
    private(set) var power: PowerState
    private(set) var lastCheckSummary: String? = nil
    private(set) var pausedUntil: Date? = nil
    private(set) var manualKeepAwake: KeepAwakeSession? = nil
    private(set) var triggerSnoozedUntil: Date? = nil
    private(set) var mascotCue: MascotCue? = nil
    private(set) var launchAtLogin: Bool
    private(set) var launchAtLoginError: String? = nil
    /// Minutes until display sleep as reported by macOS (0 = never, nil = couldn't read).
    private(set) var detectedSleepMinutes: Int? = nil
    private(set) var hasReadSleepSetting = false
    let cameraCatalog = CameraCatalog()
    let keepAwakeMonitor = KeepAwakeEnvironmentMonitor()

    // Today's stats (persisted in UserDefaults per calendar day).
    private(set) var checksToday = 0
    private(set) var heldSecondsToday: TimeInterval = 0

    // MARK: Internals

    private let assertion = DisplaySleepAssertion()
    private let sampler = CameraSampler()
    private let powerMonitor = PowerMonitor()
    @ObservationIgnored private var loopTask: Task<Void, Never>? = nil
    @ObservationIgnored private var ambientTask: Task<Void, Never>? = nil
    @ObservationIgnored private var restartTask: Task<Void, Never>? = nil
    @ObservationIgnored private var ambientCycleCount = 0
    @ObservationIgnored private var lastMascotAt: TimeInterval? = nil
    @ObservationIgnored private var lastPollAt: TimeInterval? = nil
    @ObservationIgnored private var graceStartedAt: TimeInterval? = nil
    @ObservationIgnored private var holdStartedAt: TimeInterval? = nil
    @ObservationIgnored private var statsDay = Calendar.current.startOfDay(for: Date())
    @ObservationIgnored private var hasRequestedCameraAccess = false
    @ObservationIgnored private var sleepReadAt: TimeInterval? = nil
    @ObservationIgnored private var lastDeclaredAt: TimeInterval? = nil
    @ObservationIgnored private var lastWindowCheckAt: TimeInterval? = nil
    @ObservationIgnored private var windowChecks = 0
    @ObservationIgnored private var lastKeepAwakeActivityAt: TimeInterval? = nil
    @ObservationIgnored private var terminateObserver: NSObjectProtocol? = nil

    // MARK: Init

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.enabled: true,
            Keys.idleThreshold: 20.0,
            Keys.pollInterval: 4.0,
            Keys.gracePeriod: 8.0,
            Keys.pauseOnLowPower: true,
            Keys.pauseOnBattery: false,
            Keys.onboardingComplete: false,
            Keys.detectionMode: DetectionMode.beforeSleep.rawValue,
            Keys.detectionTarget: DetectionTarget.attention.rawValue,
            Keys.leadTime: 30.0,
            Keys.selectedCamera: Self.automaticCamera,
            Keys.sleepOverrideMinutes: 0,
            Keys.headPoseTolerance: HeadPoseTolerance.standard.rawValue,
            Keys.menuBarIconStyle: MenuBarIconStyle.dynamic.rawValue,
            Keys.showMenuBarCountdown: false,
            Keys.rightClickTogglesKeepAwake: true,
            Keys.showNotchMascot: true,
            Keys.mascotOnlyWhenPeekingOrCaffeinated: false,
            Keys.selectedMascot: MascotCharacter.blinky.rawValue,
            Keys.keepAwakePreventScreenLock: true,
            Keys.keepAwakePreventSystemSleep: false,
            Keys.keepAwakeStopOnLowBattery: true,
            Keys.keepAwakeOnACPower: false,
            Keys.keepAwakeOnExternalDisplay: false,
        ])
        isEnabled = defaults.bool(forKey: Keys.enabled)
        idleThreshold = Self.clamp(defaults.double(forKey: Keys.idleThreshold), to: Self.idleThresholdRange)
        pollInterval = Self.clamp(defaults.double(forKey: Keys.pollInterval), to: Self.pollIntervalRange)
        gracePeriod = Self.clamp(defaults.double(forKey: Keys.gracePeriod), to: Self.gracePeriodRange)
        pauseOnLowPower = defaults.bool(forKey: Keys.pauseOnLowPower)
        pauseOnBattery = defaults.bool(forKey: Keys.pauseOnBattery)
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboardingComplete)
        detectionMode = DetectionMode(rawValue: defaults.string(forKey: Keys.detectionMode) ?? "") ?? .beforeSleep
        detectionTarget = DetectionTarget(rawValue: defaults.string(forKey: Keys.detectionTarget) ?? "") ?? .attention
        leadTime = Self.clamp(defaults.double(forKey: Keys.leadTime), to: Self.leadTimeRange)
        selectedCameraID = defaults.string(forKey: Keys.selectedCamera) ?? Self.automaticCamera
        sleepOverrideMinutes = defaults.integer(forKey: Keys.sleepOverrideMinutes)
        headPoseTolerance = HeadPoseTolerance(rawValue: defaults.string(forKey: Keys.headPoseTolerance) ?? "") ?? .standard

        menuBarIconStyle = MenuBarIconStyle(rawValue: defaults.string(forKey: Keys.menuBarIconStyle) ?? "") ?? .dynamic
        showMenuBarCountdown = defaults.bool(forKey: Keys.showMenuBarCountdown)
        rightClickTogglesKeepAwake = defaults.bool(forKey: Keys.rightClickTogglesKeepAwake)
        showNotchMascot = defaults.bool(forKey: Keys.showNotchMascot)
        mascotOnlyWhenPeekingOrCaffeinated = defaults.bool(forKey: Keys.mascotOnlyWhenPeekingOrCaffeinated)
        selectedMascot = MascotCharacter(rawValue: defaults.string(forKey: Keys.selectedMascot) ?? "") ?? .blinky

        keepAwakePreventScreenLock = defaults.bool(forKey: Keys.keepAwakePreventScreenLock)
        keepAwakePreventSystemSleep = defaults.bool(forKey: Keys.keepAwakePreventSystemSleep)
        keepAwakeStopOnLowBattery = defaults.bool(forKey: Keys.keepAwakeStopOnLowBattery)
        keepAwakeOnACPower = defaults.bool(forKey: Keys.keepAwakeOnACPower)
        keepAwakeOnExternalDisplay = defaults.bool(forKey: Keys.keepAwakeOnExternalDisplay)
        if let rawApps = defaults.data(forKey: Keys.keepAwakeTriggerApps),
           let decodedApps = try? JSONDecoder().decode([TriggerApp].self, from: rawApps) {
            keepAwakeTriggerApps = decodedApps
        } else {
            keepAwakeTriggerApps = []
        }

        let today = Calendar.current.startOfDay(for: Date())
        statsDay = today
        let savedDay = defaults.double(forKey: Keys.statsDayTimestamp)
        if abs(savedDay - today.timeIntervalSince1970) < 1 {
            checksToday = max(0, defaults.integer(forKey: Keys.statsChecksToday))
            heldSecondsToday = max(0, defaults.double(forKey: Keys.statsHeldSecondsToday))
        } else {
            defaults.set(today.timeIntervalSince1970, forKey: Keys.statsDayTimestamp)
            defaults.set(0, forKey: Keys.statsChecksToday)
            defaults.set(0.0, forKey: Keys.statsHeldSecondsToday)
        }

        cameraAuthorization = AVCaptureDevice.authorizationStatus(for: .video)
        power = PowerState.current()
        launchAtLogin = SMAppService.mainApp.status == .enabled

        powerMonitor.onChange = { [weak self] newState in
            self?.powerChanged(newState)
        }
        keepAwakeMonitor.onChange = { [weak self] in
            self?.settingsChanged()
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.releaseHold()
            }
        }

        startLoop()
        startAmbientMascotLoop()
    }

    // MARK: Derived UI state

    var menuBarSymbol: String {
        switch menuBarIconStyle {
        case .eye:
            if case .paused = status { return "eye.slash" }
            return (isHoldingDisplayAwake || isKeepAwakeActive) ? "eye.fill" : "eye"
        case .cup:
            if case .paused = status { return "cup.and.saucer" }
            return isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer"
        case .dynamic:
            if case .keepAwake = status { return "cup.and.saucer.fill" }
            if case .paused = status { return "eye.slash" }
            return isHoldingDisplayAwake ? "eye.fill" : "eye"
        }
    }

    var menuBarCountdownText: String? {
        guard showMenuBarCountdown else { return nil }
        switch status {
        case .keepAwake(.timed(let remaining)):
            return Self.formatCountdown(remaining)
        case .keepAwake(.indefinite):
            return "∞"
        default:
            return nil
        }
    }

    var isKeepAwakeActive: Bool {
        if case .keepAwake = status { return true }
        return false
    }

    var isManualKeepAwakeActive: Bool { manualKeepAwake != nil }

    var isManualKeepAwakeTimed: Bool {
        if case .timed = manualKeepAwake { return true }
        return false
    }

    var manualKeepAwakePresetSeconds: TimeInterval? {
        guard case .timed(_, let totalDuration) = manualKeepAwake else { return nil }
        return totalDuration
    }

    var keepAwakeFractionRemaining: Double? {
        guard case .timed(let until, let totalDuration) = manualKeepAwake, totalDuration > 0 else {
            return nil
        }
        return min(1, max(0, until.timeIntervalSinceNow / totalDuration))
    }

    var rawActiveKeepAwakeTriggerReason: String? {
        if keepAwakeOnACPower && !power.isOnBattery {
            return "On AC power"
        }
        if keepAwakeOnExternalDisplay && keepAwakeMonitor.hasExternalDisplay {
            return "External display connected"
        }
        if let app = keepAwakeMonitor.matchingApp(for: keepAwakeTriggerApps) {
            return "\(app.name) running"
        }
        return nil
    }

    var isTriggerSnoozed: Bool {
        guard let until = triggerSnoozedUntil else { return false }
        return Date() < until
    }

    var hasConfiguredKeepAwakeTriggers: Bool {
        keepAwakeOnACPower || keepAwakeOnExternalDisplay || !keepAwakeTriggerApps.isEmpty
    }

    var activeKeepAwakeTriggerReason: String? {
        guard !isTriggerSnoozed else { return nil }
        return rawActiveKeepAwakeTriggerReason
    }

    var runningTriggerCandidates: [TriggerApp] {
        let existing = Set(keepAwakeTriggerApps.map(\.bundleID))
        return keepAwakeMonitor.runningApps.filter { !existing.contains($0.bundleID) }
    }

    /// Short human status, e.g. "Attention Confirmed" or "Person Present".
    var statusTitle: String {
        switch status {
        case .starting: return "Starting…"
        case .paused(.setup): return "Finish Setup"
        case .paused(.manual): return "Paused"
        case .paused(.timed(let until)): return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
        case .paused(.onBattery): return "Paused - On Battery"
        case .paused(.lowPowerMode): return "Paused - Low Power Mode"
        case .paused(.lowBattery(let percent)): return "Paused - Low Battery (\(percent)%)"
        case .paused(.cameraDenied): return "Paused - Camera Access Denied"
        case .paused(.cameraRestricted): return "Paused - Camera Restricted"
        case .keepAwake(.indefinite): return "Keeping Awake (Indefinite)"
        case .keepAwake(.timed(let remaining)): return "Keeping Awake (\(Self.formatCountdown(remaining)) left)"
        case .keepAwake(.trigger(let reason)): return "Keeping Awake (\(reason))"
        case .userActive: return "User Active (Input)"
        case .idleMonitoring: return "Idle Monitoring"
        case .polling: return "Polling Camera"
        case .attentionConfirmed:
            return detectionTarget == .person ? "Person Present" : "Attention Confirmed"
        case .gracePeriod(let remaining):
            return detectionTarget == .person
                ? "Presence Grace (\(remaining)s left)"
                : "Look-Away Grace (\(remaining)s left)"
        case .noAttention:
            return detectionTarget == .person
                ? "No Person - Display May Sleep"
                : "No Attention - Display May Sleep"
        case .tooDark: return "Too Dark to See"
        case .cameraInUse: return "Camera In Use (Video Call)"
        case .displayAsleep: return "Display Asleep"
        case .screenLocked: return "Screen Locked"
        case .cameraUnavailable: return "Camera Unavailable"
        case .watching: return "Idle Monitoring"
        case .sleepSettingOff: return "Display Sleep Is Off"
        case .heldByOtherApp: return "Display Held On By Another App"
        }
    }

    /// Status line as shown in the menu, e.g. "Status: Attention Confirmed".
    var statusText: String { "Status: \(statusTitle)" }

    var detailText: String? {
        switch status {
        case .keepAwake:
            var parts = ["Display sleep"]
            if keepAwakePreventScreenLock { parts.append("screen lock") }
            if keepAwakePreventSystemSleep { parts.append("system sleep") }
            let joined: String
            switch parts.count {
            case 1: joined = parts[0]
            case 2: joined = "\(parts[0]) & \(parts[1])"
            default: joined = "\(parts.dropLast().joined(separator: ", ")) & \(parts.last ?? "")"
            }
            return "\(joined) disabled. Camera stays off."
        case .cameraUnavailable(let reason): return reason
        case .tooDark:
            return detectionTarget == .person
                ? "Room seems too dark for a presence check."
                : "Room seems too dark for a face check."
        case .cameraInUse: return "Another app is using the camera, so Blink won't interrupt."
        case .userActive:
            return detectionMode == .continuous
                ? "Camera off. Checks start after \(Int(idleThreshold)) s without input."
                : "Camera off while you're using your Mac."
        case .watching(let checkIn):
            return "Camera off. Next check in \(Self.formatDuration(checkIn)), just before your display would sleep."
        case .sleepSettingOff: return "Your Mac never sleeps the display, so there's nothing to extend."
        case .heldByOtherApp: return "Another app is already keeping the display on. Camera stays off."
        case .paused(.setup): return "Open the welcome guide to get started."
        case .paused(.onBattery): return "Resumes automatically when you plug in."
        case .paused(.lowPowerMode), .paused(.lowBattery(_)): return "Resumes automatically when power allows."
        case .paused(.cameraDenied), .paused(.cameraRestricted): return "Allow camera access in System Settings."
        case .paused: return nil
        default: return lastCheckSummary
        }
    }

    var statusKind: StatusKind {
        switch status {
        case .paused(.cameraDenied), .paused(.cameraRestricted), .paused(.setup), .cameraUnavailable(_): return .warning
        case .paused: return .paused
        case .keepAwake: return .holding
        case .cameraInUse, .tooDark: return .monitoring
        default: return isHoldingDisplayAwake ? .holding : .monitoring
        }
    }

    var needsCameraSettings: Bool {
        cameraAuthorization == .denied || cameraAuthorization == .restricted
    }

    var isTemporarilyPaused: Bool { pausedUntil != nil }

    /// The preset matching the current values, or nil for custom values.
    var activePreset: DetectionPreset? {
        DetectionPreset.allCases.first {
            $0.values.idle == idleThreshold && $0.values.poll == pollInterval && $0.values.grace == gracePeriod
        }
    }

    /// Time the display has been held awake today, including the current hold.
    var heldDurationToday: TimeInterval {
        heldSecondsToday + (holdStartedAt.map { Self.uptime() - $0 } ?? 0)
    }

    var todaySummary: String {
        let minutes = Int(heldDurationToday / 60)
        let held = minutes < 1 ? "under a minute" : "\(minutes) min"
        return "Today: screen kept on \(held) · \(checksToday) camera checks"
    }

    // MARK: Display sleep & camera selection

    /// Seconds of inactivity before macOS sleeps the display, or nil if it never does.
    var effectiveSleepTimeout: TimeInterval? {
        if sleepOverrideMinutes > 0 { return Double(sleepOverrideMinutes) * 60 }
        switch detectedSleepMinutes {
        case 0?: return nil
        case let minutes?: return Double(minutes) * 60
        case nil: return Self.assumedSleepSeconds
        }
    }

    /// True when the system setting couldn't be read and no override is set.
    var sleepTimeoutIsAssumed: Bool {
        sleepOverrideMinutes == 0 && hasReadSleepSetting && detectedSleepMinutes == nil
    }

    var systemSleepDescription: String {
        switch detectedSleepMinutes {
        case 0?: return "never"
        case let minutes?: return "\(minutes) min"
        case nil: return hasReadSleepSetting ? "couldn't read, assuming 2 min" : "reading…"
        }
    }

    /// Camera to pass to the sampler; nil means "whatever macOS prefers".
    var resolvedCameraID: String? {
        guard selectedCameraID != Self.automaticCamera,
              cameraCatalog.option(withID: selectedCameraID) != nil
        else { return nil }
        return selectedCameraID
    }

    func refreshDisplaySleepSetting() async {
        detectedSleepMinutes = await DisplaySleepSettings.readMinutes()
        hasReadSleepSetting = true
        sleepReadAt = Self.uptime()
    }

    /// For views: re-read the setting (and the camera list) when a window opens.
    func refreshEnvironment() {
        cameraCatalog.refresh()
        keepAwakeMonitor.refresh()
        Task { [weak self] in
            await self?.refreshDisplaySleepSetting()
        }
    }

    /// Captures a single diagnostic burst using the current camera, target, & angle tolerance.
    func runPoseTest() async -> PoseTestReading {
        await sampler.testPose(
            cameraID: resolvedCameraID,
            target: detectionTarget,
            maxYaw: headPoseTolerance.maxYaw,
            maxPitch: headPoseTolerance.maxPitch
        )
    }

    func previewMascot(_ mood: MascotMood, duration: TimeInterval = 2.6) {
        triggerMascot(mood, duration: duration, force: true)
    }

    private func triggerMascot(_ mood: MascotMood, duration: TimeInterval = 2.2, force: Bool = false) {
        guard showNotchMascot || force else { return }
        if !force {
            if mascotOnlyWhenPeekingOrCaffeinated && mood.isAmbientOnly {
                return
            }
            let requiredInactivity = min(Self.activeWindow, idleThreshold)
            guard InputIdleMonitor.secondsSinceLastInput() >= requiredInactivity else { return }
            lastMascotAt = Self.uptime()
        }
        mascotCue = MascotCue(character: selectedMascot, mood: mood, duration: duration, isPreview: force)
    }

    // MARK: User actions

    func apply(_ preset: DetectionPreset) {
        let values = preset.values
        idleThreshold = values.idle
        pollInterval = values.poll
        gracePeriod = values.grace
    }

    func pause(for duration: TimeInterval) {
        manualKeepAwake = nil
        pausedUntil = Date().addingTimeInterval(duration)
        settingsChanged()
    }

    func resume() {
        pausedUntil = nil
        if isEnabled { settingsChanged() } else { isEnabled = true }
    }

    // MARK: Keep Awake Actions

    func startKeepAwakeIndefinitely() {
        pausedUntil = nil
        triggerSnoozedUntil = nil
        lastKeepAwakeActivityAt = nil
        manualKeepAwake = .indefinite
        setStatus(.keepAwake(.indefinite))
        settingsChanged()
    }

    func startKeepAwake(for duration: TimeInterval) {
        guard duration > 0 else { return }
        pausedUntil = nil
        triggerSnoozedUntil = nil
        lastKeepAwakeActivityAt = nil
        let until = Date().addingTimeInterval(duration)
        manualKeepAwake = .timed(until: until, totalDuration: duration)
        setStatus(.keepAwake(.timed(remaining: max(1, Int(duration.rounded(.up))))))
        settingsChanged()
    }

    func extendKeepAwake(by delta: TimeInterval) {
        guard delta > 0, case .timed(let until, let totalDuration) = manualKeepAwake else { return }
        let base = max(Date(), until)
        let newUntil = base.addingTimeInterval(delta)
        let newRemaining = max(1, newUntil.timeIntervalSinceNow)
        let newTotal = max(totalDuration, newRemaining)
        manualKeepAwake = .timed(until: newUntil, totalDuration: newTotal)
        setStatus(.keepAwake(.timed(remaining: Int(newRemaining.rounded(.up)))))
        settingsChanged()
    }

    func stopKeepAwake() {
        manualKeepAwake = nil
        lastKeepAwakeActivityAt = nil
        releaseHold()
        settingsChanged()
    }

    func toggleQuickKeepAwake() {
        guard hasCompletedOnboarding else { return }
        if isManualKeepAwakeActive {
            stopKeepAwake()
        } else {
            startKeepAwakeIndefinitely()
        }
    }

    func snoozeActiveKeepAwakeTrigger(for duration: TimeInterval = triggerSnoozeDuration) {
        triggerSnoozedUntil = Date().addingTimeInterval(duration)
        releaseHold()
        settingsChanged()
    }

    func resumeSnoozedTriggers() {
        triggerSnoozedUntil = nil
        settingsChanged()
    }

    func addTriggerApp(_ app: TriggerApp) {
        guard !keepAwakeTriggerApps.contains(where: { $0.bundleID == app.bundleID }) else { return }
        keepAwakeTriggerApps.append(app)
        keepAwakeTriggerApps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func removeTriggerApp(bundleID: String) {
        keepAwakeTriggerApps.removeAll { $0.bundleID == bundleID }
    }

    func chooseTriggerApp() {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.message = "Blink will keep your display and screen lock disabled while this app is running."
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        addTriggerApp(TriggerApp(bundleID: bundleID, name: name))
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        persist(true, Keys.onboardingComplete)
        settingsChanged()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openCameraPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Re-reads camera permission (e.g. when a window opens, in case the user
    /// just changed it in System Settings).
    func refreshCameraAuthorization() {
        let current = AVCaptureDevice.authorizationStatus(for: .video)
        guard current != cameraAuthorization else { return }
        cameraAuthorization = current
        settingsChanged()
    }

    /// Shows the system camera prompt (only if the user hasn't answered it yet).
    func requestCameraAccess() {
        guard cameraAuthorization == .notDetermined, !hasRequestedCameraAccess else { return }
        hasRequestedCameraAccess = true
        Task { [weak self] in
            _ = await AVCaptureDevice.requestAccess(for: .video)
            self?.hasRequestedCameraAccess = false
            self?.refreshCameraAuthorization()
        }
    }

    // MARK: State machine loop

    private func settingsChanged() {
        if currentActiveKeepAwake() == nil, let reason = currentPauseReason() {
            enterPaused(reason)
        }
        // Coalesce rapid changes (e.g. dragging a slider) into one loop restart.
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.startLoop()
        }
    }

    /// Assigns the status only when it actually changed, so SwiftUI doesn't
    /// re-render the menu and windows on every idle tick.
    private func setStatus(_ newStatus: MonitorStatus) {
        if status != newStatus { status = newStatus }
    }

    private func powerChanged(_ newState: PowerState) {
        power = newState
        sleepReadAt = nil   // the display-sleep timeout differs between battery and adapter
        settingsChanged()
    }

    private func startLoop() {
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = await self.tick()
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func startAmbientMascotLoop() {
        ambientTask?.cancel()
        ambientTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !Task.isCancelled else { return }
                self.performAmbientMascotBeatIfAppropriate()
            }
        }
    }

    private func performAmbientMascotBeatIfAppropriate() {
        guard showNotchMascot,
              hasCompletedOnboarding,
              !SessionState.isScreenLocked(),
              !SessionState.isMainDisplayAsleep()
        else { return }

        switch status {
        case .userActive, .polling, .cameraInUse, .cameraUnavailable:
            return
        default:
            break
        }

        // Only peek when the user is actually inactive (no recent keyboard/mouse input).
        let requiredInactivity = max(Self.activeWindow, idleThreshold)
        guard InputIdleMonitor.secondsSinceLastInput() >= requiredInactivity else { return }

        let now = Self.uptime()
        let cooldown: TimeInterval = isKeepAwakeActive ? 75 : 110
        if let lastMascotAt, now - lastMascotAt < cooldown {
            return
        }

        switch status {
        case .keepAwake(.indefinite):
            triggerMascot(.caffeinated("∞"), duration: 2.6)
        case .keepAwake(.timed(let remaining)):
            triggerMascot(.caffeinated(Self.formatCountdown(remaining)), duration: 2.6)
        case .keepAwake(.trigger):
            triggerMascot(.caffeinated("AUTO"), duration: 2.6)
        case .paused:
            guard !mascotOnlyWhenPeekingOrCaffeinated else { return }
            ambientCycleCount += 1
            if ambientCycleCount % 2 == 0 {
                triggerMascot(.sleepyZzz, duration: 2.2)
            }
        default:
            guard !mascotOnlyWhenPeekingOrCaffeinated else { return }
            ambientCycleCount += 1
            let mood: MascotMood
            switch ambientCycleCount % 3 {
            case 0: mood = .sleepyZzz
            case 1: mood = .curiousPeek
            default: mood = .waving
            }
            triggerMascot(mood, duration: 2.2)
        }
    }

    /// Runs one step of the state machine and returns how long to wait before the next one.
    private func tick() async -> TimeInterval {
        rollStatsIfNewDay()
        let authorization = AVCaptureDevice.authorizationStatus(for: .video)
        if authorization != cameraAuthorization { cameraAuthorization = authorization }

        if let until = pausedUntil, Date() >= until {
            pausedUntil = nil
        }
        if let snoozedUntil = triggerSnoozedUntil, Date() >= snoozedUntil {
            triggerSnoozedUntil = nil
        } else if triggerSnoozedUntil != nil, rawActiveKeepAwakeTriggerReason == nil {
            // If the snoozed condition cleared (e.g. unplugged or app quit), reset snooze automatically.
            triggerSnoozedUntil = nil
        }
        if case .timed(let until, _) = manualKeepAwake, Date() >= until {
            manualKeepAwake = nil
            lastKeepAwakeActivityAt = nil
            releaseHold()
        }

        if !hasCompletedOnboarding {
            enterPaused(.setup)
            return Self.pausedCheckInterval
        }

        // Low-battery safety cutoff applies to Keep Awake too if enabled.
        if let lowBatteryReason = lowBatterySafeguardReason() {
            if manualKeepAwake != nil {
                manualKeepAwake = nil
                lastKeepAwakeActivityAt = nil
            }
            enterPaused(lowBatteryReason)
            return Self.pausedCheckInterval
        }

        // Keep Awake mode (Caffeine / Amphetamine): takes priority over Attention Aware
        // and keeps the camera completely off.
        if let activeKeepAwake = currentActiveKeepAwake() {
            return tickKeepAwake(activeKeepAwake)
        }

        // Leaving Keep Awake mode: make sure any system sleep assertion is released.
        assertion.releaseSystem()
        lastKeepAwakeActivityAt = nil

        if isEnabled && cameraAuthorization == .notDetermined {
            requestCameraAccess()
        }

        // 0. Safeguards: manual or timed pause, power, permissions.
        if let reason = currentPauseReason() {
            enterPaused(reason)
            if let until = pausedUntil {
                return max(0.5, min(Self.pausedCheckInterval, until.timeIntervalSinceNow))
            }
            return Self.pausedCheckInterval
        }

        // Never poll the camera or hold the display while it's locked or asleep.
        if SessionState.isScreenLocked() {
            resetActivity(to: .screenLocked)
            return Self.inputCheckInterval
        }
        if SessionState.isMainDisplayAsleep() {
            resetActivity(to: .displayAsleep)
            return Self.inputCheckInterval
        }

        // A. Input idle detection: camera off and no assertion while the user is typing or moving the mouse.
        let hidIdle = InputIdleMonitor.secondsSinceLastInput()
        if detectionMode == .beforeSleep {
            return await tickBeforeSleep(hidIdle: hidIdle)
        }
        let idle = hidIdle
        if idle < idleThreshold {
            resetActivity(to: .userActive)
            // Wake up exactly when the idle threshold will be crossed, but at least every 2 s.
            return max(0.25, min(Self.inputCheckInterval, idleThreshold - idle))
        }

        // D. Grace period expiry (checked between polls too, so release happens on time).
        let now = Self.uptime()
        if let started = graceStartedAt, now - started >= gracePeriod {
            releaseHold()
            setStatus(.noAttention)
        }

        // B + C. Duty-cycled single-frame check.
        let pollDue = lastPollAt.map { now - $0 >= pollInterval } ?? true
        if pollDue {
            lastPollAt = now
            setStatus(.polling)
            triggerMascot(.peekingCheck, duration: 3.0)
            let result = await sampler.check(
                cameraID: resolvedCameraID,
                target: detectionTarget,
                maxYaw: headPoseTolerance.maxYaw,
                maxPitch: headPoseTolerance.maxPitch
            )

            // State may have changed while the camera was running.
            if Task.isCancelled { return 0 }
            if currentActiveKeepAwake() != nil {
                return 0.1
            }
            if let reason = currentPauseReason() {
                enterPaused(reason)
                return Self.pausedCheckInterval
            }
            if result != .cancelled { recordCheck() }
            handle(result, at: Self.uptime())
        } else {
            refreshWaitingStatus(at: now)
        }

        return nextDelay(at: Self.uptime())
    }

    // MARK: Keep Awake tick

    private enum ActiveKeepAwakeSource {
        case indefinite
        case timed(Date)
        case trigger(String)
    }

    private func currentActiveKeepAwake() -> ActiveKeepAwakeSource? {
        if let manual = manualKeepAwake {
            switch manual {
            case .indefinite:
                return .indefinite
            case .timed(let until, _) where Date() < until:
                return .timed(until)
            case .timed:
                return nil
            }
        }
        if let triggerReason = activeKeepAwakeTriggerReason {
            return .trigger(triggerReason)
        }
        return nil
    }

    private func lowBatterySafeguardReason() -> PauseReason? {
        guard keepAwakeStopOnLowBattery,
              power.isOnBattery,
              let percent = power.batteryPercent,
              percent < Self.lowBatteryThreshold
        else { return nil }
        return .lowBattery(percent: percent)
    }

    private func tickKeepAwake(_ source: ActiveKeepAwakeSource) -> TimeInterval {
        sampler.cancelInFlight()
        if let cue = mascotCue, !cue.isPreview, InputIdleMonitor.secondsSinceLastInput() < 2 {
            mascotCue = nil
        }
        resetSleepWindow()
        lastPollAt = nil
        graceStartedAt = nil

        if SessionState.isScreenLocked() {
            // If user manually locked the screen, stop asserting display wake,
            // but keep system sleep prevented if requested (e.g., long downloads).
            assertion.release()
            flushActiveHoldTime()
            isHoldingDisplayAwake = false
            if keepAwakePreventSystemSleep {
                assertion.acquireSystem()
            } else {
                assertion.releaseSystem()
            }
            setStatus(.screenLocked)
            return Self.inputCheckInterval
        }

        _ = beginHold()
        if keepAwakePreventSystemSleep {
            assertion.acquireSystem()
        } else {
            assertion.releaseSystem()
        }

        let now = Self.uptime()
        var nextActivityDelay = Self.watchPollCap
        if keepAwakePreventScreenLock {
            let sinceActivity = lastKeepAwakeActivityAt.map { now - $0 } ?? .infinity
            if sinceActivity >= Self.keepAwakeActivityInterval {
                assertion.declareUserActivity()
                lastKeepAwakeActivityAt = now
                nextActivityDelay = Self.keepAwakeActivityInterval
            } else {
                nextActivityDelay = max(1, Self.keepAwakeActivityInterval - sinceActivity)
            }
        }

        switch source {
        case .indefinite:
            setStatus(.keepAwake(.indefinite))
            return min(nextActivityDelay, Self.watchPollCap)

        case .timed(let until):
            let remaining = max(1, Int(until.timeIntervalSinceNow.rounded(.up)))
            setStatus(.keepAwake(.timed(remaining: remaining)))
            let uiRefreshCap: TimeInterval = (showMenuBarCountdown || remaining <= 90) ? 1 : 15
            return max(0.5, min(nextActivityDelay, min(uiRefreshCap, until.timeIntervalSinceNow)))

        case .trigger(let reason):
            setStatus(.keepAwake(.trigger(reason)))
            return min(nextActivityDelay, Self.watchPollCap)
        }
    }

    // MARK: Before-sleep mode

    /// Stay dark until shortly before macOS would dim and sleep the display,
    /// then take one check. If the user is looking (or present), reset the system idle timer.
    private func tickBeforeSleep(hidIdle: TimeInterval) async -> TimeInterval {
        // Typing or moving the mouse: camera off, nothing to extend.
        if hidIdle < Self.activeWindow {
            resetActivity(to: .userActive)
            resetSleepWindow()
            return max(0.5, Self.activeWindow - hidIdle)
        }

        let now = Self.uptime()
        if sleepReadAt.map({ now - $0 > Self.sleepSettingRefreshInterval }) ?? true {
            await refreshDisplaySleepSetting()
            if Task.isCancelled { return 0 }
        }

        guard let timeout = effectiveSleepTimeout else {
            resetActivity(to: .sleepSettingOff)
            resetSleepWindow()
            return 30
        }
        if DisplaySleepAssertion.isDisplayHeldAwakeByAnyone() {
            resetActivity(to: .heldByOtherApp)
            resetSleepWindow()
            return Self.watchPollCap
        }

        // Our own "idle clock": declaring user activity resets macOS's timer,
        // but not the HID idle time, so track the reset ourselves.
        let sinceDeclared = lastDeclaredAt.map { now - $0 } ?? .infinity
        let idle = min(hidIdle, sinceDeclared)
        let checkpoint = checkpointIdle(for: timeout)

        if idle < checkpoint {
            let remaining = checkpoint - idle
            setStatus(isHoldingDisplayAwake ? .attentionConfirmed : .watching(checkIn: Int(remaining.rounded(.up))))
            return max(0.5, min(Self.watchPollCap, remaining))
        }

        // In the pre-sleep window: a couple of checks at most, spaced apart.
        guard windowChecks < Self.maxWindowChecks else {
            setStatus(.noAttention)
            return Self.pausedCheckInterval   // wait for the user to come back
        }
        let spacing = max(4, leadTime / 2)
        if let last = lastWindowCheckAt, now - last < spacing {
            return max(0.5, last + spacing - now)
        }
        lastWindowCheckAt = now
        setStatus(.polling)
        triggerMascot(.peekingCheck, duration: 3.0)
        let result = await sampler.check(
            cameraID: resolvedCameraID,
            target: detectionTarget,
            maxYaw: headPoseTolerance.maxYaw,
            maxPitch: headPoseTolerance.maxPitch
        )

        if Task.isCancelled { return 0 }
        if currentActiveKeepAwake() != nil {
            return 0.1
        }
        if let reason = currentPauseReason() {
            enterPaused(reason)
            return Self.pausedCheckInterval
        }
        if result != .cancelled { recordCheck() }
        handleBeforeSleep(result, idleBeforeReset: idle)
        return 0.5
    }

    /// Idle time (seconds) at which the pre-sleep check happens.
    private func checkpointIdle(for timeout: TimeInterval) -> TimeInterval {
        timeout > leadTime * 2 ? timeout - leadTime : max(5, timeout * 0.5)
    }

    private func handleBeforeSleep(_ result: AttentionCheckResult, idleBeforeReset: TimeInterval) {
        switch result {
        case .attention(let yaw, let pitch):
            lastCheckSummary = "Last check: facing screen (\(Self.describe(yaw: yaw, pitch: pitch)))"
            confirmBeforeSleep(idleBeforeReset: idleBeforeReset)

        case .personPresent(let viaFace, let yaw, let pitch):
            lastCheckSummary = viaFace
                ? "Last check: person detected (\(Self.describe(yaw: yaw, pitch: pitch)))"
                : "Last check: person detected (upper body)"
            confirmBeforeSleep(idleBeforeReset: idleBeforeReset)

        case .lookingAway(let yaw, let pitch):
            lastCheckSummary = "Last check: face turned away (\(Self.describe(yaw: yaw, pitch: pitch)))"
            triggerMascot(.noAttention, duration: 1.6)
            windowCheckFailed(.noAttention)

        case .noFace:
            lastCheckSummary = detectionTarget == .person
                ? "Last check: no person detected"
                : "Last check: no face detected"
            triggerMascot(.noAttention, duration: 1.6)
            windowCheckFailed(.noAttention)

        case .tooDark:
            lastCheckSummary = detectionTarget == .person
                ? "Last check: room too dark for person detection"
                : "Last check: room too dark for face detection"
            triggerMascot(.tooDark, duration: 1.8)
            windowCheckFailed(.tooDark)

        case .inUseByAnotherApp:
            lastCheckSummary = "Last check skipped: camera is in use by another app"
            isHoldingDisplayAwake = false
            setStatus(.cameraInUse)

        case .unavailable(let reason):
            lastCheckSummary = "Last check failed: \(reason)"
            windowCheckFailed(.cameraUnavailable(reason))

        case .notAuthorized:
            cameraAuthorization = AVCaptureDevice.authorizationStatus(for: .video)
            if let reason = currentPauseReason() { enterPaused(reason) }

        case .cancelled:
            break
        }
    }

    private func confirmBeforeSleep(idleBeforeReset: TimeInterval) {
        if assertion.declareUserActivity() {
            addHeldSeconds(idleBeforeReset)
            lastDeclaredAt = Self.uptime()
            lastWindowCheckAt = nil
            windowChecks = 0
            isHoldingDisplayAwake = true
            setStatus(.attentionConfirmed)
            triggerMascot(.happyConfirmed, duration: 1.6)
        } else {
            windowChecks += 1
            setStatus(.cameraUnavailable("Couldn't reset the display sleep timer"))
        }
    }

    private func windowCheckFailed(_ newStatus: MonitorStatus) {
        windowChecks += 1
        isHoldingDisplayAwake = false
        setStatus(newStatus)
    }

    private func resetSleepWindow() {
        lastDeclaredAt = nil
        lastWindowCheckAt = nil
        windowChecks = 0
    }

    private static func formatDuration(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let rest = seconds % 60
        if minutes == 0 { return "\(rest) s" }
        return rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) s"
    }

    static func formatCountdown(_ seconds: Int) -> String {
        if seconds >= 3600 {
            let hours = seconds / 3600
            let mins = (seconds % 3600) / 60
            return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
        }
        if seconds >= 60 {
            let mins = (seconds + 59) / 60
            return "\(mins)m"
        }
        return "\(seconds)s"
    }

    private func handle(_ result: AttentionCheckResult, at now: TimeInterval) {
        switch result {
        case .attention(let yaw, let pitch):
            lastCheckSummary = "Last check: facing screen (\(Self.describe(yaw: yaw, pitch: pitch)))"
            confirmContinuousHold()

        case .personPresent(let viaFace, let yaw, let pitch):
            lastCheckSummary = viaFace
                ? "Last check: person detected (\(Self.describe(yaw: yaw, pitch: pitch)))"
                : "Last check: person detected (upper body)"
            confirmContinuousHold()

        case .lookingAway(let yaw, let pitch):
            lastCheckSummary = "Last check: face turned away (\(Self.describe(yaw: yaw, pitch: pitch)))"
            triggerMascot(.noAttention, duration: 1.6)
            noAttention(at: now, fallback: .noAttention)

        case .noFace:
            lastCheckSummary = detectionTarget == .person
                ? "Last check: no person detected"
                : "Last check: no face detected"
            triggerMascot(.noAttention, duration: 1.6)
            noAttention(at: now, fallback: .noAttention)

        case .tooDark:
            lastCheckSummary = detectionTarget == .person
                ? "Last check: room too dark for person detection"
                : "Last check: room too dark for face detection"
            triggerMascot(.tooDark, duration: 1.8)
            noAttention(at: now, fallback: .tooDark)

        case .inUseByAnotherApp:
            lastCheckSummary = "Last check skipped: camera is in use by another app"
            noAttention(at: now, fallback: .cameraInUse)

        case .unavailable(let reason):
            lastCheckSummary = "Last check failed: \(reason)"
            // Fail safe: treat as no attention so the display can still sleep.
            noAttention(at: now, fallback: .cameraUnavailable(reason))

        case .notAuthorized:
            cameraAuthorization = AVCaptureDevice.authorizationStatus(for: .video)
            if let reason = currentPauseReason() { enterPaused(reason) }

        case .cancelled:
            break
        }
    }

    private func confirmContinuousHold() {
        graceStartedAt = nil
        if beginHold() {
            setStatus(.attentionConfirmed)
            triggerMascot(.happyConfirmed, duration: 1.6)
        } else {
            setStatus(.cameraUnavailable("Couldn't create the display-sleep assertion"))
        }
    }

    /// No attention on this poll: start or continue the grace period, then release.
    private func noAttention(at now: TimeInterval, fallback: MonitorStatus) {
        guard assertion.isHeld else {
            graceStartedAt = nil
            setStatus(fallback)
            return
        }
        let started = graceStartedAt ?? now
        graceStartedAt = started
        let remaining = gracePeriod - (now - started)
        if remaining <= 0 {
            releaseHold()
            setStatus(fallback)
        } else {
            setStatus(.gracePeriod(remaining: Int(remaining.rounded(.up))))
        }
    }

    private func refreshWaitingStatus(at now: TimeInterval) {
        if let started = graceStartedAt {
            setStatus(.gracePeriod(remaining: max(1, Int((gracePeriod - (now - started)).rounded(.up)))))
            return
        }
        switch status {
        case .starting, .userActive, .paused, .displayAsleep, .screenLocked, .polling, .keepAwake:
            setStatus(isHoldingDisplayAwake ? .attentionConfirmed : .idleMonitoring)
        default:
            break   // keep showing the last poll result
        }
    }

    private func nextDelay(at now: TimeInterval) -> TimeInterval {
        var delay = Self.inputCheckInterval
        if let last = lastPollAt { delay = min(delay, last + pollInterval - now) }
        if let started = graceStartedAt { delay = min(delay, started + gracePeriod - now) }
        return max(0.2, delay)
    }

    // MARK: Pause / reset helpers

    private func currentPauseReason() -> PauseReason? {
        if !hasCompletedOnboarding { return .setup }
        if !isEnabled { return .manual }
        if let until = pausedUntil, Date() < until { return .timed(until: until) }
        if pauseOnBattery && power.isOnBattery { return .onBattery }
        if pauseOnLowPower {
            if power.isLowPowerMode { return .lowPowerMode }
            if power.isOnBattery, let percent = power.batteryPercent, percent < Self.lowBatteryThreshold {
                return .lowBattery(percent: percent)
            }
        }
        switch cameraAuthorization {
        case .denied: return .cameraDenied
        case .restricted: return .cameraRestricted
        default: return nil
        }
    }

    private func enterPaused(_ reason: PauseReason) {
        sampler.cancelInFlight()
        releaseHold()
        lastPollAt = nil
        lastCheckSummary = nil
        setStatus(.paused(reason))
    }

    /// The user is active (or the screen is off): camera stays off, no assertion.
    private func resetActivity(to newStatus: MonitorStatus) {
        releaseHold()
        lastPollAt = nil
        if let cue = mascotCue, !cue.isPreview {
            mascotCue = nil
        }
        setStatus(newStatus)
    }

    private func beginHold() -> Bool {
        guard assertion.acquire() else { return false }
        if holdStartedAt == nil { holdStartedAt = Self.uptime() }
        isHoldingDisplayAwake = true
        return true
    }

    private func releaseHold() {
        assertion.releaseAll()
        flushActiveHoldTime()
        isHoldingDisplayAwake = false
        graceStartedAt = nil
    }

    private func flushActiveHoldTime() {
        guard let started = holdStartedAt else { return }
        addHeldSeconds(Self.uptime() - started)
        holdStartedAt = nil
    }

    private func recordCheck() {
        checksToday += 1
        persistStats()
    }

    private func addHeldSeconds(_ delta: TimeInterval) {
        guard delta > 0 else { return }
        heldSecondsToday += delta
        persistStats()
    }

    private func rollStatsIfNewDay() {
        let today = Calendar.current.startOfDay(for: Date())
        guard today != statsDay else { return }
        statsDay = today
        checksToday = 0
        heldSecondsToday = 0
        if holdStartedAt != nil { holdStartedAt = Self.uptime() }
        persistStats()
    }

    private func persistStats() {
        let defaults = UserDefaults.standard
        defaults.set(statsDay.timeIntervalSince1970, forKey: Keys.statsDayTimestamp)
        defaults.set(checksToday, forKey: Keys.statsChecksToday)
        defaults.set(heldSecondsToday, forKey: Keys.statsHeldSecondsToday)
    }

    // MARK: Utilities

    private func persist(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private static func uptime() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func describe(yaw: Double?, pitch: Double?) -> String {
        func degrees(_ radians: Double?) -> String {
            guard let radians else { return "n/a" }
            return "\(Int((radians * 180 / .pi).rounded()))°"
        }
        return "yaw \(degrees(yaw)), pitch \(degrees(pitch))"
    }
}
