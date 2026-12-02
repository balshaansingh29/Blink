//
//  StatusBarController.swift
//  Blink
//
//  Native AppKit NSStatusItem + NSMenu controller.
//  Using NSStatusBar directly (instead of SwiftUI MenuBarExtra) provides a
//  stable autosaveName, fixed icon width, and full Accessibility support so
//  menu bar managers like Hidden Bar, Ice, and Bartender work reliably.
//

import AppKit
import Observation

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private static let statusItemAutosaveName = "app.blink.Blink.statusItem"
    private static let fixedItemLength: CGFloat = 28

    private let controller: AttentionController
    private let updater: AppUpdater
    private let openSettings: (SettingsTab?) -> Void
    private let showWelcome: () -> Void
    private let showUpdater: (Bool) -> Void

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var currentSymbol: String?
    private var currentTooltip: String?
    private var isInstalled = false

    init(
        controller: AttentionController,
        updater: AppUpdater,
        openSettings: @escaping (SettingsTab?) -> Void,
        showWelcome: @escaping () -> Void,
        showUpdater: @escaping (Bool) -> Void
    ) {
        self.controller = controller
        self.updater = updater
        self.openSettings = openSettings
        self.showWelcome = showWelcome
        self.showUpdater = showUpdater
        super.init()
        self.menu.delegate = self
        self.menu.autoenablesItems = false
    }

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        let item = NSStatusBar.system.statusItem(withLength: Self.fixedItemLength)
        item.autosaveName = Self.statusItemAutosaveName
        item.menu = menu

        if let button = item.button {
            button.setAccessibilityTitle("Blink")
            button.imagePosition = .imageOnly
        }

        statusItem = item
        observeAppearance()
    }

    // MARK: - Reactive icon & tooltip observation

    private func observeAppearance() {
        guard isInstalled else { return }
        withObservationTracking {
            let symbol = controller.menuBarSymbol
            let tooltip = "Blink — \(controller.statusTitle)"
            applyAppearance(symbol: symbol, tooltip: tooltip)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeAppearance()
            }
        }
    }

    private func applyAppearance(symbol: String, tooltip: String) {
        guard let button = statusItem?.button else { return }
        if symbol != currentSymbol {
            currentSymbol = symbol
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Blink")
            image?.isTemplate = true
            button.image = image
        }
        if tooltip != currentTooltip {
            currentTooltip = tooltip
            button.toolTip = tooltip
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    // MARK: - Menu construction

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        // 1. Onboarding prompt if unfinished
        if !controller.hasCompletedOnboarding {
            menu.addItem(actionItem(
                title: "Finish Setting Up Blink…",
                symbol: "sparkles",
                action: #selector(handleShowWelcome)
            ))
            menu.addItem(.separator())
        }

        // 2. Keep Awake right at the top for one-motion access
        let keepAwakeMenu = NSMenu()
        keepAwakeMenu.autoenablesItems = false

        let indefiniteItem = actionItem(
            title: "Indefinitely",
            symbol: "infinity",
            action: #selector(handleKeepAwakeIndefinite),
            enabled: controller.hasCompletedOnboarding
        )
        if case .indefinite = controller.manualKeepAwake {
            indefiniteItem.state = .on
        }
        keepAwakeMenu.addItem(indefiniteItem)
        keepAwakeMenu.addItem(.separator())

        for (title, seconds) in [
            ("15 Minutes", 15 * 60),
            ("30 Minutes", 30 * 60),
            ("1 Hour", 60 * 60),
            ("2 Hours", 2 * 60 * 60),
            ("5 Hours", 5 * 60 * 60),
        ] {
            keepAwakeMenu.addItem(actionItem(
                title: title,
                action: #selector(handleKeepAwakeDuration(_:)),
                representedObject: NSNumber(value: seconds),
                enabled: controller.hasCompletedOnboarding
            ))
        }

        keepAwakeMenu.addItem(.separator())

        let lockItem = actionItem(
            title: "Disable Screen Lock",
            symbol: "lock.open",
            action: #selector(handleToggleKeepAwakePreventScreenLock)
        )
        lockItem.state = controller.keepAwakePreventScreenLock ? .on : .off
        keepAwakeMenu.addItem(lockItem)

        let systemSleepItem = actionItem(
            title: "Prevent System Sleep",
            symbol: "cpu",
            action: #selector(handleToggleKeepAwakePreventSystemSleep)
        )
        systemSleepItem.state = controller.keepAwakePreventSystemSleep ? .on : .off
        keepAwakeMenu.addItem(systemSleepItem)

        keepAwakeMenu.addItem(.separator())
        keepAwakeMenu.addItem(actionItem(
            title: "Triggers & Custom Duration…",
            symbol: "slider.horizontal.3",
            action: #selector(handleOpenKeepAwakeSettings)
        ))

        menu.addItem(submenuItem(
            title: keepAwakeMenuTitle(),
            symbol: controller.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
            submenu: keepAwakeMenu,
            enabled: controller.hasCompletedOnboarding
        ))

        if controller.isManualKeepAwakeActive {
            menu.addItem(actionItem(
                title: "Stop Keeping Awake",
                symbol: "stop.circle",
                action: #selector(handleStopKeepAwake),
                keyEquivalent: "k"
            ))
        } else if case .keepAwake(.trigger(let reason)) = controller.status {
            menu.addItem(infoItem("Auto-Active: \(reason)"))
        }

        menu.addItem(.separator())

        // 3. Attention Aware controls + compact live status
        menu.addItem(NSMenuItem.sectionHeader(title: "Attention Aware"))

        let attentionItem = actionItem(
            title: "Enable Attention Aware",
            symbol: controller.isEnabled ? "eye" : "eye.slash",
            action: #selector(handleToggleAttentionAware),
            keyEquivalent: "e",
            enabled: controller.hasCompletedOnboarding
        )
        attentionItem.state = controller.isEnabled ? .on : .off
        menu.addItem(attentionItem)

        if controller.isTemporarilyPaused {
            menu.addItem(actionItem(
                title: "Resume Now",
                symbol: "play.circle",
                action: #selector(handleResume)
            ))
        } else {
            let pauseMenu = NSMenu()
            pauseMenu.autoenablesItems = false
            for (title, seconds) in [
                ("15 Minutes", 15 * 60),
                ("1 Hour", 60 * 60),
                ("3 Hours", 3 * 60 * 60),
            ] {
                pauseMenu.addItem(actionItem(
                    title: title,
                    action: #selector(handlePauseDuration(_:)),
                    representedObject: NSNumber(value: seconds)
                ))
            }
            menu.addItem(submenuItem(
                title: "Pause For",
                symbol: "pause.circle",
                submenu: pauseMenu,
                enabled: controller.isEnabled && controller.hasCompletedOnboarding
            ))
        }

        if controller.needsCameraSettings {
            menu.addItem(actionItem(
                title: "Grant Camera Access…",
                symbol: "video.slash",
                action: #selector(handleOpenCameraPrivacy)
            ))
        }

        menu.addItem(infoItem(statusSummaryLine(), symbol: statusSummarySymbol()))
        if let detail = controller.detailText {
            menu.addItem(infoItem(detail))
        }

        menu.addItem(.separator())

        // 4. Quick Options
        menu.addItem(NSMenuItem.sectionHeader(title: "Options"))

        let modeMenu = NSMenu()
        modeMenu.autoenablesItems = false
        for mode in DetectionMode.allCases {
            let item = actionItem(
                title: mode.title,
                symbol: mode.symbol,
                action: #selector(handleSelectMode(_:)),
                representedObject: mode.rawValue
            )
            item.state = controller.detectionMode == mode ? .on : .off
            modeMenu.addItem(item)
        }
        if controller.detectionMode == .continuous {
            modeMenu.addItem(.separator())
            modeMenu.addItem(NSMenuItem.sectionHeader(title: "Detection Style"))
            for preset in DetectionPreset.allCases {
                let item = actionItem(
                    title: preset.title,
                    symbol: preset.symbol,
                    action: #selector(handleSelectPreset(_:)),
                    representedObject: preset.rawValue
                )
                item.state = controller.activePreset == preset ? .on : .off
                modeMenu.addItem(item)
            }
        }
        menu.addItem(submenuItem(
            title: "Mode: \(controller.detectionMode.title)",
            symbol: controller.detectionMode.symbol,
            submenu: modeMenu
        ))

        let cameraMenu = NSMenu()
        cameraMenu.autoenablesItems = false
        let autoTitle = controller.cameraCatalog.preferredName.map { "Automatic (\($0))" } ?? "Automatic"
        let autoItem = actionItem(
            title: autoTitle,
            action: #selector(handleSelectCamera(_:)),
            representedObject: AttentionController.automaticCamera
        )
        autoItem.state = controller.selectedCameraID == AttentionController.automaticCamera ? .on : .off
        cameraMenu.addItem(autoItem)
        cameraMenu.addItem(.separator())
        for option in controller.cameraCatalog.options {
            let item = actionItem(
                title: option.name,
                symbol: option.symbol,
                action: #selector(handleSelectCamera(_:)),
                representedObject: option.id
            )
            item.state = controller.selectedCameraID == option.id ? .on : .off
            cameraMenu.addItem(item)
        }
        menu.addItem(submenuItem(title: cameraMenuTitle(), symbol: "camera", submenu: cameraMenu))

        let batteryItem = actionItem(
            title: "Disable on Battery",
            symbol: "battery.50",
            action: #selector(handleTogglePauseOnBattery)
        )
        batteryItem.state = controller.pauseOnBattery ? .on : .off
        menu.addItem(batteryItem)

        menu.addItem(.separator())

        // 5. Updates, Settings, Quit
        if let release = updater.availableRelease {
            menu.addItem(actionItem(
                title: "Update Available (v\(release.version))…",
                symbol: "arrow.down.circle.fill",
                action: #selector(handleShowAvailableUpdate)
            ))
        }

        menu.addItem(actionItem(
            title: "Settings…",
            symbol: "gearshape",
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        ))
        menu.addItem(actionItem(
            title: "Check for Updates…",
            symbol: "arrow.triangle.2.circlepath",
            action: #selector(handleCheckForUpdates)
        ))

        menu.addItem(.separator())

        menu.addItem(actionItem(
            title: "Quit Blink",
            symbol: "power",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        ))
    }

    // MARK: - Formatting helpers

    private func keepAwakeMenuTitle() -> String {
        switch controller.status {
        case .keepAwake(.indefinite):
            return "Keep Awake For (Indefinite)"
        case .keepAwake(.timed(let remaining)):
            return "Keep Awake For (\(AttentionController.formatCountdown(remaining)) left)"
        default:
            return "Keep Awake For"
        }
    }

    private func statusSummaryLine() -> String {
        if controller.hasCompletedOnboarding {
            let minutes = Int(controller.heldDurationToday / 60)
            if minutes >= 1 {
                return "\(controller.statusTitle) · \(minutes)m today"
            }
        }
        return controller.statusTitle
    }

    private func statusSummarySymbol() -> String {
        switch controller.statusKind {
        case .holding: return "checkmark.circle.fill"
        case .monitoring: return "eye"
        case .paused: return "pause.circle"
        case .warning: return "exclamationmark.triangle"
        }
    }

    private func cameraMenuTitle() -> String {
        let name: String
        if controller.selectedCameraID == AttentionController.automaticCamera {
            name = "Automatic"
        } else if let option = controller.cameraCatalog.options.first(where: { $0.id == controller.selectedCameraID }) {
            name = option.name
        } else {
            name = "Camera"
        }
        let clipped = name.count > 22 ? String(name.prefix(21)) + "…" : name
        return "Camera: \(clipped)"
    }

    // MARK: - Item builders

    private func infoItem(_ title: String, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            image.isTemplate = true
            item.image = image
        }
        return item
    }

    private func actionItem(
        title: String,
        symbol: String? = nil,
        action: Selector,
        representedObject: Any? = nil,
        keyEquivalent: String = "",
        enabled: Bool = true
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.representedObject = representedObject
        item.isEnabled = enabled
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            image.isTemplate = true
            item.image = image
        }
        return item
    }

    private func submenuItem(
        title: String,
        symbol: String,
        submenu: NSMenu,
        enabled: Bool = true
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        item.isEnabled = enabled
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            image.isTemplate = true
            item.image = image
        }
        return item
    }

    // MARK: - Actions

    @objc private func handleStopKeepAwake() {
        controller.stopKeepAwake()
    }

    @objc private func handleKeepAwakeIndefinite() {
        controller.startKeepAwakeIndefinitely()
    }

    @objc private func handleKeepAwakeDuration(_ sender: NSMenuItem) {
        guard let seconds = (sender.representedObject as? NSNumber)?.doubleValue else { return }
        controller.startKeepAwake(for: seconds)
    }

    @objc private func handleToggleKeepAwakePreventScreenLock() {
        controller.keepAwakePreventScreenLock.toggle()
    }

    @objc private func handleToggleKeepAwakePreventSystemSleep() {
        controller.keepAwakePreventSystemSleep.toggle()
    }

    @objc private func handleOpenKeepAwakeSettings() {
        openSettings(.keepAwake)
    }

    @objc private func handleToggleAttentionAware() {
        controller.isEnabled.toggle()
    }

    @objc private func handleResume() {
        controller.resume()
    }

    @objc private func handlePauseDuration(_ sender: NSMenuItem) {
        guard let seconds = (sender.representedObject as? NSNumber)?.doubleValue else { return }
        controller.pause(for: seconds)
    }

    @objc private func handleSelectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DetectionMode(rawValue: raw) else { return }
        controller.detectionMode = mode
    }

    @objc private func handleSelectPreset(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = DetectionPreset(rawValue: raw) else { return }
        controller.apply(preset)
    }

    @objc private func handleSelectCamera(_ sender: NSMenuItem) {
        guard let cameraID = sender.representedObject as? String else { return }
        controller.selectedCameraID = cameraID
    }

    @objc private func handleTogglePauseOnBattery() {
        controller.pauseOnBattery.toggle()
    }

    @objc private func handleOpenCameraPrivacy() {
        controller.openCameraPrivacySettings()
    }

    @objc private func handleOpenSettings() {
        openSettings(nil)
    }

    @objc private func handleShowAvailableUpdate() {
        showUpdater(false)
    }

    @objc private func handleCheckForUpdates() {
        showUpdater(true)
    }

    @objc private func handleShowWelcome() {
        showWelcome()
    }

    @objc private func handleQuit() {
        NSApplication.shared.terminate(nil)
    }
}
