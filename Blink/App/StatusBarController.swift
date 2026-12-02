//
//  StatusBarController.swift
//  Blink
//
//  Native AppKit NSStatusItem + NSMenu controller.
//  Using NSStatusBar directly (instead of SwiftUI MenuBarExtra) provides a
//  stable autosaveName, predictable sizing, and full Accessibility support so
//  menu bar managers like Hidden Bar, Ice, and Bartender work reliably.
//

import AppKit
import Observation
import SwiftUI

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
    private var currentCountdownText: String?
    private var currentTooltip: String?
    private var isInstalled = false
    private var isMenuOpen = false
    private var rightClickMonitor: Any?

    // Live-updated menu references when the user selects/stops Keep Awake without closing the menu.
    private weak var heroHostingView: NSView?
    private weak var quickStripHostingView: NSView?
    private weak var keepAwakeTopItem: NSMenuItem?
    private weak var keepAwakeIndefiniteItem: NSMenuItem?
    private var keepAwakeDurationItems: [TimeInterval: NSMenuItem] = [:]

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
        installRightClickMonitor()
        observeAppearance()
    }

    private func installRightClickMonitor() {
        guard rightClickMonitor == nil else { return }
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            let eventWindowNumber = event.windowNumber
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self,
                      self.controller.rightClickTogglesKeepAwake,
                      let buttonWindow = self.statusItem?.button?.window,
                      eventWindowNumber == buttonWindow.windowNumber
                else {
                    return false
                }
                self.controller.toggleQuickKeepAwake()
                return true
            }
            return consumed ? nil : event
        }
    }

    // MARK: - Reactive icon, countdown & tooltip observation

    private func observeAppearance() {
        guard isInstalled else { return }
        withObservationTracking {
            let symbol = controller.menuBarSymbol
            let countdown = controller.menuBarCountdownText
            let tooltip = "Blink — \(controller.statusTitle)"
            applyAppearance(symbol: symbol, countdown: countdown, tooltip: tooltip)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeAppearance()
            }
        }
    }

    private func applyAppearance(symbol: String, countdown: String?, tooltip: String) {
        guard let item = statusItem, let button = item.button else { return }

        if symbol != currentSymbol {
            currentSymbol = symbol
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Blink")
            image?.isTemplate = true
            button.image = image
        }

        if countdown != currentCountdownText {
            currentCountdownText = countdown
            if let countdown {
                item.length = NSStatusItem.variableLength
                button.imagePosition = .imageLeading
                button.attributedTitle = NSAttributedString(
                    string: " \(countdown)",
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                    ]
                )
            } else {
                button.title = ""
                button.imagePosition = .imageOnly
                item.length = Self.fixedItemLength
            }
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

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        observeOpenMenu()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }

    private func observeOpenMenu() {
        guard isMenuOpen else { return }
        withObservationTracking {
            _ = controller.status
            _ = controller.manualKeepAwake
            _ = controller.isTriggerSnoozed
            _ = controller.detectionTarget
            syncOpenKeepAwakeItems()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeOpenMenu()
            }
        }
    }

    private func syncOpenKeepAwakeItems() {
        if let top = keepAwakeTopItem {
            top.title = keepAwakeMenuTitle()
            let symbol = controller.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer"
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                image.isTemplate = true
                top.image = image
            }
        }

        if let indefiniteItem = keepAwakeIndefiniteItem {
            if case .indefinite = controller.manualKeepAwake {
                indefiniteItem.state = .on
            } else {
                indefiniteItem.state = .off
            }
        }

        for (seconds, item) in keepAwakeDurationItems {
            item.state = controller.manualKeepAwakePresetSeconds == seconds ? .on : .off
        }

        resizeHostedViewIfNeeded(heroHostingView)
        resizeHostedViewIfNeeded(quickStripHostingView)
    }

    private func updateHostedViewHeight(_ hostingView: NSView?, to height: CGFloat) {
        guard let hostingView else { return }
        let targetHeight = ceil(height)
        RunLoop.main.perform(inModes: [.eventTracking, .common]) { [weak hostingView] in
            MainActor.assumeIsolated {
                guard let hostingView, abs(hostingView.frame.height - targetHeight) > 0.5 else { return }
                hostingView.setFrameSize(NSSize(width: MenuHeroCard.menuWidth, height: targetHeight))
            }
        }
    }

    private func resizeHostedViewIfNeeded(_ hostingView: NSView?) {
        guard let hostingView else { return }
        RunLoop.main.perform(inModes: [.eventTracking, .common]) { [weak hostingView] in
            MainActor.assumeIsolated {
                guard let hostingView else { return }
                hostingView.layoutSubtreeIfNeeded()
                let targetHeight = ceil(hostingView.fittingSize.height)
                if abs(hostingView.frame.height - targetHeight) > 0.5 {
                    hostingView.setFrameSize(NSSize(width: MenuHeroCard.menuWidth, height: targetHeight))
                }
            }
        }
    }

    // MARK: - Menu construction

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        keepAwakeDurationItems.removeAll()

        // 1. Living mascot status card
        let heroCard = MenuHeroCard(
            controller: controller,
            onQuickAction: { [weak self] in
                self?.handleHeroQuickAction()
            },
            onHeightChange: { [weak self] height in
                self?.updateHostedViewHeight(self?.heroHostingView, to: height)
            }
        )
        let heroItem = hostedItem(heroCard)
        heroHostingView = heroItem.view
        menu.addItem(heroItem)

        if !controller.hasCompletedOnboarding {
            menu.addItem(actionItem(
                title: "Finish Setting Up Blink…",
                symbol: "sparkles",
                action: #selector(handleShowWelcome)
            ))
        }

        // 2. Keep Awake right at the top: submenu + one-tap quick pills & animated Stop/+15m/Snooze actions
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
        keepAwakeIndefiniteItem = indefiniteItem
        keepAwakeMenu.addItem(indefiniteItem)
        keepAwakeMenu.addItem(.separator())

        for (title, seconds) in [
            ("15 Minutes", 15 * 60),
            ("30 Minutes", 30 * 60),
            ("1 Hour", 60 * 60),
            ("2 Hours", 2 * 60 * 60),
            ("5 Hours", 5 * 60 * 60),
        ] {
            let interval = TimeInterval(seconds)
            let item = actionItem(
                title: title,
                action: #selector(handleKeepAwakeDuration(_:)),
                representedObject: NSNumber(value: seconds),
                enabled: controller.hasCompletedOnboarding
            )
            if controller.manualKeepAwakePresetSeconds == interval {
                item.state = .on
            }
            keepAwakeDurationItems[interval] = item
            keepAwakeMenu.addItem(item)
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

        let topKeepAwake = submenuItem(
            title: keepAwakeMenuTitle(),
            symbol: controller.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
            submenu: keepAwakeMenu,
            enabled: controller.hasCompletedOnboarding
        )
        keepAwakeTopItem = topKeepAwake
        menu.addItem(topKeepAwake)

        let pillStrip = KeepAwakeQuickStrip(
            controller: controller,
            onStartDuration: { [weak self] seconds in
                self?.controller.startKeepAwake(for: seconds)
                self?.syncOpenKeepAwakeItems()
            },
            onStartIndefinite: { [weak self] in
                self?.controller.startKeepAwakeIndefinitely()
                self?.syncOpenKeepAwakeItems()
            },
            onExtend15m: { [weak self] in
                self?.controller.extendKeepAwake(by: 15 * 60)
                self?.syncOpenKeepAwakeItems()
            },
            onStop: { [weak self] in
                self?.controller.stopKeepAwake()
                self?.syncOpenKeepAwakeItems()
            },
            onSnoozeTrigger: { [weak self] in
                self?.controller.snoozeActiveKeepAwakeTrigger()
                self?.syncOpenKeepAwakeItems()
            },
            onResumeTriggers: { [weak self] in
                self?.controller.resumeSnoozedTriggers()
                self?.syncOpenKeepAwakeItems()
            },
            onHeightChange: { [weak self] height in
                self?.updateHostedViewHeight(self?.quickStripHostingView, to: height)
            }
        )
        let stripItem = hostedItem(pillStrip)
        quickStripHostingView = stripItem.view
        menu.addItem(stripItem)

        menu.addItem(.separator())

        // 3. Attention Aware controls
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

        let targetMenu = NSMenu()
        targetMenu.autoenablesItems = false
        for target in DetectionTarget.allCases {
            let item = actionItem(
                title: target.title,
                symbol: target.symbol,
                action: #selector(handleSelectDetectionTarget(_:)),
                representedObject: target.rawValue
            )
            item.state = controller.detectionTarget == target ? .on : .off
            targetMenu.addItem(item)
        }
        menu.addItem(submenuItem(
            title: "Detect: \(controller.detectionTarget.shortTitle)",
            symbol: controller.detectionTarget.symbol,
            submenu: targetMenu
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

    private func hostedItem<Content: View>(_ view: Content) -> NSMenuItem {
        let item = NSMenuItem()
        let hostingView = NSHostingView(rootView: view)
        hostingView.setFrameSize(NSSize(width: MenuHeroCard.menuWidth, height: 10))
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        hostingView.frame = NSRect(
            origin: .zero,
            size: NSSize(width: MenuHeroCard.menuWidth, height: ceil(fitting.height))
        )
        item.view = hostingView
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

    private func handleHeroQuickAction() {
        menu.cancelTracking()
        if !controller.hasCompletedOnboarding {
            showWelcome()
        } else if controller.needsCameraSettings {
            controller.openCameraPrivacySettings()
        } else if controller.isTemporarilyPaused || !controller.isEnabled {
            controller.resume()
        }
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

    @objc private func handleSelectDetectionTarget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let target = DetectionTarget(rawValue: raw) else { return }
        controller.detectionTarget = target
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
