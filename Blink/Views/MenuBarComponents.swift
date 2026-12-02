//
//  MenuBarComponents.swift
//  Blink
//
//  Expressive SwiftUI views hosted inside Blink's native AppKit NSMenu,
//  plus shared mood presentation used by Settings.
//

import SwiftUI

// MARK: - Height Preference Helper

private struct MenuHostedHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Personality Copy & Appearance

struct MenuMood {
    let headline: String
    let subtitle: String
    let badgeText: String
    let accentGradient: LinearGradient
    let accentColor: Color
    let badgeShadow: Color
    let symbol: String
    let shouldBlink: Bool
    let shouldPulse: Bool
    let badgeValue: String?
    let progress: Double?
}

extension AttentionController {
    private var detectionBadgeText: String {
        detectionTarget == .person ? "\(detectionMode.title) · Person" : detectionMode.title
    }

    var menuMood: MenuMood {
        let isPersonMode = detectionTarget == .person

        switch status {
        case .keepAwake(.indefinite):
            return MenuMood(
                headline: "Wired on espresso",
                subtitle: "Screen stays wide awake indefinitely — camera's napping.",
                badgeText: "Keep Awake",
                accentGradient: Self.keepAwakeGradient,
                accentColor: .orange,
                badgeShadow: .orange,
                symbol: "cup.and.saucer.fill",
                shouldBlink: false,
                shouldPulse: true,
                badgeValue: "∞",
                progress: nil
            )
        case .keepAwake(.timed(let remaining)):
            return MenuMood(
                headline: "Caffeinated",
                subtitle: keepAwakeDetailSubtitle,
                badgeText: "Keep Awake",
                accentGradient: Self.keepAwakeGradient,
                accentColor: .orange,
                badgeShadow: .orange,
                symbol: "cup.and.saucer.fill",
                shouldBlink: false,
                shouldPulse: true,
                badgeValue: Self.formatCountdown(remaining),
                progress: keepAwakeFractionRemaining
            )
        case .keepAwake(.trigger(let reason)):
            return MenuMood(
                headline: "Auto-caffeinated",
                subtitle: "Triggered by \(reason.lowercased()) — zero camera peeks.",
                badgeText: "Smart Trigger",
                accentGradient: Self.keepAwakeGradient,
                accentColor: .orange,
                badgeShadow: .orange,
                symbol: "cup.and.saucer.fill",
                shouldBlink: false,
                shouldPulse: true,
                badgeValue: "AUTO",
                progress: nil
            )
        case .attentionConfirmed:
            return MenuMood(
                headline: isPersonMode ? "You're still here" : "I see you there",
                subtitle: isPersonMode
                    ? "Keeping the screen bright while someone is nearby."
                    : "Holding the screen bright while you read.",
                badgeText: detectionBadgeText,
                accentGradient: Self.holdingGradient,
                accentColor: Color(red: 0.14, green: 0.78, blue: 0.56),
                badgeShadow: .green,
                symbol: isPersonMode ? "person.fill" : "eye.fill",
                shouldBlink: !isPersonMode,
                shouldPulse: true,
                badgeValue: nil,
                progress: nil
            )
        case .gracePeriod(let remaining):
            return MenuMood(
                headline: isPersonMode ? "Still nearby?" : "Still reading?",
                subtitle: "Stepping back in \(remaining)s if you've wandered off.",
                badgeText: detectionBadgeText,
                accentGradient: Self.holdingGradient,
                accentColor: Color(red: 0.14, green: 0.78, blue: 0.56),
                badgeShadow: .green,
                symbol: isPersonMode ? "person.fill" : "eye.fill",
                shouldBlink: !isPersonMode,
                shouldPulse: false,
                badgeValue: "\(remaining)s",
                progress: gracePeriod > 0 ? min(1, max(0, Double(remaining) / gracePeriod)) : nil
            )
        case .userActive:
            return MenuMood(
                headline: "You've got the wheel",
                subtitle: "Hands are moving, so my camera's fast asleep.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "eye",
                shouldBlink: true,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .watching(let checkIn):
            return MenuMood(
                headline: "Resting my eyes",
                subtitle: "Next quick peek in \(Self.formatCountdown(checkIn)) before sleep.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "eye",
                shouldBlink: true,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .idleMonitoring:
            return MenuMood(
                headline: "Keeping watch",
                subtitle: "Quietly making sure your page doesn't fade.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "eye",
                shouldBlink: true,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .polling:
            return MenuMood(
                headline: "Quick peek…",
                subtitle: isPersonMode
                    ? "Checking if someone is in front of the screen."
                    : "Checking if you're still looking at the screen.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: isPersonMode ? "person.fill" : "eye.fill",
                shouldBlink: false,
                shouldPulse: true,
                badgeValue: nil,
                progress: nil
            )
        case .noAttention:
            return MenuMood(
                headline: "Nobody home",
                subtitle: "Stepping aside — your Mac can sleep whenever it's ready.",
                badgeText: detectionBadgeText,
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: isPersonMode ? "person.slash" : "eye.slash",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .tooDark:
            return MenuMood(
                headline: "A bit too dark",
                subtitle: "Room's too dim to spot you — display can sleep as usual.",
                badgeText: "Low Light",
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: "moon.stars.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .cameraInUse:
            return MenuMood(
                headline: "On a call?",
                subtitle: "Another app is using your camera — stepping back quietly.",
                badgeText: "Camera Busy",
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "video.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .heldByOtherApp:
            return MenuMood(
                headline: "Sharing the shift",
                subtitle: "Another app is keeping your screen awake right now.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "sparkles",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .sleepSettingOff:
            return MenuMood(
                headline: "Already wide awake",
                subtitle: "Display sleep is set to Never — nothing for me to guard.",
                badgeText: detectionBadgeText,
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "sun.max.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.setup):
            return MenuMood(
                headline: "Hey, I'm Blink!",
                subtitle: "Finish the quick setup so I know when to peek.",
                badgeText: "Setup",
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "hand.wave.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.manual):
            return MenuMood(
                headline: "Taking a breather",
                subtitle: "Snoozed for now. Tap Turn on whenever you're ready.",
                badgeText: "Paused",
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: "eye.slash",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.timed(let until)):
            return MenuMood(
                headline: "On a coffee break",
                subtitle: "Back on watch at \(until.formatted(date: .omitted, time: .shortened)).",
                badgeText: "Snoozed",
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: "pause.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.onBattery):
            return MenuMood(
                headline: "Saving battery",
                subtitle: "Resting on battery — I'll perk up when you plug in.",
                badgeText: "Battery",
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: "battery.50",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.lowPowerMode), .paused(.lowBattery(_)):
            return MenuMood(
                headline: "Low-battery nap",
                subtitle: "Conserving power until your Mac is charged up.",
                badgeText: "Low Power",
                accentGradient: LinearGradient(
                    colors: [Color.orange.opacity(0.85), Color.secondary.opacity(0.7)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                accentColor: .orange,
                badgeShadow: .clear,
                symbol: "battery.25",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .paused(.cameraDenied), .paused(.cameraRestricted):
            return MenuMood(
                headline: "Blindfolded",
                subtitle: isPersonMode
                    ? "Grant camera permission so I can tell when you're nearby."
                    : "Grant camera permission so I can tell when you're reading.",
                badgeText: "Permission",
                accentGradient: Self.warningGradient,
                accentColor: .orange,
                badgeShadow: .orange,
                symbol: "video.slash.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .cameraUnavailable(let reason):
            return MenuMood(
                headline: "Camera shy",
                subtitle: reason,
                badgeText: "Camera",
                accentGradient: Self.warningGradient,
                accentColor: .orange,
                badgeShadow: .orange,
                symbol: "exclamationmark.triangle.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .displayAsleep, .screenLocked:
            return MenuMood(
                headline: "Lights out",
                subtitle: "Screen's asleep — I'll wake right up when you do.",
                badgeText: "Asleep",
                accentGradient: Self.mutedGradient,
                accentColor: .secondary,
                badgeShadow: .clear,
                symbol: "moon.zzz.fill",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        case .starting:
            return MenuMood(
                headline: "Waking up…",
                subtitle: "Getting everything ready for you.",
                badgeText: "Blink",
                accentGradient: Theme.gradient,
                accentColor: Theme.teal,
                badgeShadow: Theme.indigo,
                symbol: "eye",
                shouldBlink: false,
                shouldPulse: false,
                badgeValue: nil,
                progress: nil
            )
        }
    }

    private var keepAwakeDetailSubtitle: String {
        var parts = ["Display sleep"]
        if keepAwakePreventScreenLock { parts.append("screen lock") }
        if keepAwakePreventSystemSleep { parts.append("system sleep") }
        let summary: String
        switch parts.count {
        case 1: summary = parts[0]
        case 2: summary = "\(parts[0]) & \(parts[1])"
        default: summary = "\(parts.dropLast().joined(separator: ", ")) & \(parts.last ?? "")"
        }
        return "\(summary) disabled."
    }

    private static var keepAwakeGradient: LinearGradient {
        LinearGradient(
            colors: [Color.orange, Color(red: 0.96, green: 0.68, blue: 0.16)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private static var holdingGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.14, green: 0.78, blue: 0.56), Theme.teal],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private static var mutedGradient: LinearGradient {
        LinearGradient(
            colors: [Color.secondary.opacity(0.75), Color.secondary.opacity(0.55)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private static var warningGradient: LinearGradient {
        LinearGradient(
            colors: [Color.orange, Color.red.opacity(0.85)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Hero Status Card

struct MenuHeroCard: View {
    static let menuWidth: CGFloat = 314

    let controller: AttentionController
    let onQuickAction: @MainActor () -> Void
    var onHeightChange: @MainActor @Sendable (CGFloat) -> Void = { _ in }

    @State private var isClosed = false
    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mood = controller.menuMood

        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 11) {
                badgeView(mood: mood)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mood.headline)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .contentTransition(.interpolate)

                        Spacer(minLength: 4)

                        if let value = mood.badgeValue {
                            Text(value)
                                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(mood.accentColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(mood.accentColor.opacity(0.15), in: Capsule())
                                .contentTransition(.numericText())
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }

                    Text(mood.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(1.5)
                        .contentTransition(.interpolate)
                }
            }

            if let progress = mood.progress {
                MoodProgressBar(progress: progress, gradient: mood.accentGradient, height: 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }

            HStack(spacing: 6) {
                Text(mood.badgeText.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(mood.accentColor == .secondary ? .secondary : mood.accentColor)

                Text("•")
                    .font(.system(size: 9))
                    .foregroundStyle(.quaternary)

                Text(footerStatText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if let actionTitle = quickActionTitle {
                    Button(actionTitle, action: onQuickAction)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(mood.accentColor == .secondary ? Theme.teal : mood.accentColor)
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(mood.accentGradient.opacity(0.075))
                }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(mood.accentColor.opacity(0.16), lineWidth: 0.75)
        )
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .frame(width: Self.menuWidth)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84), value: controller.status.animationCategory)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .preference(key: MenuHostedHeightKey.self, value: proxy.size.height)
            }
        }
        .onPreferenceChange(MenuHostedHeightKey.self) { height in
            if height > 0 {
                Task { @MainActor in
                    onHeightChange(height)
                }
            }
        }
        .task(id: mood.shouldBlink) {
            isClosed = false
            guard mood.shouldBlink, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                withAnimation(.easeIn(duration: 0.06)) { isClosed = true }
                try? await Task.sleep(for: .milliseconds(100))
                withAnimation(.easeOut(duration: 0.13)) { isClosed = false }
            }
        }
        .task(id: mood.shouldPulse) {
            isPulsing = false
            guard mood.shouldPulse, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    private func badgeView(mood: MenuMood) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return ZStack {
            if mood.shouldPulse {
                shape
                    .stroke(mood.accentColor.opacity(isPulsing ? 0.45 : 0.15), lineWidth: 1.5)
                    .frame(width: 42, height: 42)
                    .scaleEffect(isPulsing ? 1.06 : 0.98)
            }
            shape
                .fill(mood.accentGradient)
                .overlay(shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                .overlay {
                    Image(systemName: mood.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .scaleEffect(x: 1, y: (mood.shouldBlink && isClosed) ? 0.1 : 1)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 38, height: 38)
                .shadow(color: mood.badgeShadow.opacity(0.26), radius: 5, y: 2)
        }
        .frame(width: 42, height: 42)
    }

    private var quickActionTitle: String? {
        if !controller.hasCompletedOnboarding { return "Set up →" }
        if controller.needsCameraSettings { return "Allow Camera →" }
        if controller.isTemporarilyPaused { return "Resume →" }
        if case .paused(.manual) = controller.status { return "Turn on →" }
        return nil
    }

    private var footerStatText: String {
        let mins = Int(controller.heldDurationToday / 60)
        if mins >= 1 {
            return "\(mins)m awake today · \(controller.checksToday) peeks"
        }
        return controller.checksToday == 1 ? "1 peek today" : "\(controller.checksToday) peeks today"
    }
}

// MARK: - Quick Keep Awake Pill Strip + Animated Stop / Extend / Snooze Actions

struct KeepAwakeQuickStrip: View {
    let controller: AttentionController
    let onStartDuration: @MainActor (TimeInterval) -> Void
    let onStartIndefinite: @MainActor () -> Void
    let onExtend15m: @MainActor () -> Void
    let onStop: @MainActor () -> Void
    let onSnoozeTrigger: @MainActor () -> Void
    let onResumeTriggers: @MainActor () -> Void
    var onHeightChange: @MainActor @Sendable (CGFloat) -> Void = { _ in }

    @Namespace private var pillSelectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Chip: Identifiable {
        let id: String
        let label: String
        let accessibilityLabel: String
        let seconds: TimeInterval?
    }

    private let chips: [Chip] = [
        Chip(id: "15m", label: "15m", accessibilityLabel: "Keep awake for 15 minutes", seconds: 15 * 60),
        Chip(id: "30m", label: "30m", accessibilityLabel: "Keep awake for 30 minutes", seconds: 30 * 60),
        Chip(id: "1h", label: "1h", accessibilityLabel: "Keep awake for 1 hour", seconds: 60 * 60),
        Chip(id: "2h", label: "2h", accessibilityLabel: "Keep awake for 2 hours", seconds: 2 * 60 * 60),
        Chip(id: "inf", label: "∞", accessibilityLabel: "Keep awake indefinitely", seconds: nil),
    ]

    var body: some View {
        let spring = Animation.spring(response: 0.34, dampingFraction: 0.82)

        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(chips) { chip in
                    KeepAwakePillButton(
                        label: chip.label,
                        accessibilityLabel: chip.accessibilityLabel,
                        isSelected: isSelected(chip),
                        isEnabled: controller.hasCompletedOnboarding,
                        selectionNamespace: pillSelectionNamespace
                    ) {
                        withAnimation(reduceMotion ? nil : spring) {
                            if let seconds = chip.seconds {
                                onStartDuration(seconds)
                            } else {
                                onStartIndefinite()
                            }
                        }
                    }
                }
            }

            if controller.isManualKeepAwakeActive {
                HStack(spacing: 6) {
                    if controller.isManualKeepAwakeTimed {
                        ExtendKeepAwakePillButton {
                            withAnimation(reduceMotion ? nil : spring) {
                                onExtend15m()
                            }
                        }
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .opacity.combined(with: .scale(scale: 0.92))
                        )
                    }

                    StopKeepAwakePillButton {
                        withAnimation(reduceMotion ? nil : spring) {
                            onStop()
                        }
                    }
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.96)),
                            removal: .opacity.combined(with: .scale(scale: 0.96))
                        )
                )
            } else if case .keepAwake(.trigger(let reason)) = controller.status {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text("Auto-Active: \(reason)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Snooze 1h") {
                        withAnimation(reduceMotion ? nil : spring) {
                            onSnoozeTrigger()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if controller.isTriggerSnoozed && controller.hasConfiguredKeepAwakeTriggers {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Text("Smart triggers snoozed")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Resume") {
                        withAnimation(reduceMotion ? nil : spring) {
                            onResumeTriggers()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.teal)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.teal.opacity(0.14), in: Capsule())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(width: MenuHeroCard.menuWidth)
        .animation(reduceMotion ? nil : spring, value: controller.isManualKeepAwakeActive)
        .animation(reduceMotion ? nil : spring, value: controller.isManualKeepAwakeTimed)
        .animation(reduceMotion ? nil : spring, value: controller.manualKeepAwake)
        .animation(reduceMotion ? nil : spring, value: controller.isTriggerSnoozed)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .preference(key: MenuHostedHeightKey.self, value: proxy.size.height)
            }
        }
        .onPreferenceChange(MenuHostedHeightKey.self) { height in
            if height > 0 {
                Task { @MainActor in
                    onHeightChange(height)
                }
            }
        }
    }

    private func isSelected(_ chip: Chip) -> Bool {
        switch controller.manualKeepAwake {
        case .indefinite:
            return chip.seconds == nil
        case .timed(_, let totalDuration):
            return chip.seconds == totalDuration
        case nil:
            return false
        }
    }
}

private struct KeepAwakePillButton: View {
    let label: String
    let accessibilityLabel: String
    let isSelected: Bool
    let isEnabled: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .rounded))
                .foregroundStyle(isSelected ? Color.white : (isEnabled ? Color.primary : Color.secondary))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHovered && isEnabled && !isSelected ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06))
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.orange, Color(red: 0.96, green: 0.68, blue: 0.16)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .matchedGeometryEffect(id: "selectedPillHighlight", in: selectionNamespace)
                        }
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 0.75)
                }
                .scaleEffect(isHovered && isEnabled ? 1.02 : 1)
                .animation(.snappy(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityLabel)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var borderColor: Color {
        if isSelected { return Color.orange.opacity(0.85) }
        return Color.primary.opacity(isHovered ? 0.2 : 0.08)
    }
}

private struct ExtendKeepAwakePillButton: View {
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("+15m")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isHovered ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.orange : Color.primary.opacity(0.07))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isHovered ? 0.0 : 0.12), lineWidth: 0.75)
            }
            .scaleEffect(isHovered ? 1.01 : 1)
            .animation(.snappy(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Extend Keep Awake by 15 minutes")
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct StopKeepAwakePillButton: View {
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Stop Keeping Awake")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isHovered ? Color.white : Color.orange)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.orange : Color.orange.opacity(0.12))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.orange.opacity(isHovered ? 0.9 : 0.35), lineWidth: 0.75)
            }
            .scaleEffect(isHovered ? 1.01 : 1)
            .animation(.snappy(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop Keeping Awake")
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
