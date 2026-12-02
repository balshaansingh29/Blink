//
//  NotchMascotWindow.swift
//  Blink
//
//  A lightweight, click-through top-center NSPanel anchored seamlessly to the
//  MacBook hardware notch (or top center screen edge on non-notched displays)
//  with a pure device-black (#000000) notch silhouette that extends smoothly
//  during inactivity checks, Keep Awake sessions, and ambient moments.
//

import AppKit
import Observation
import SwiftUI

private let deviceBlack = Color(nsColor: NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1))

@MainActor
final class NotchMascotController {
    private static let panelWidth: CGFloat = 240
    private static let panelHeight: CGFloat = 112

    private let controller: AttentionController
    private var panel: NSPanel?
    private let state = MascotStageState()
    private var lastCueID: UUID?
    private var hideTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?
    private var isStarted = false

    init(controller: AttentionController) {
        self.controller = controller
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.positionPanelIfVisible()
            }
        }

        observeMascotCues()
    }

    private func observeMascotCues() {
        withObservationTracking {
            let cue = controller.mascotCue
            handleCueUpdate(cue)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeMascotCues()
            }
        }
    }

    private func handleCueUpdate(_ cue: MascotCue?) {
        guard let cue else {
            dismissImmediately()
            return
        }
        guard cue.id != lastCueID else { return }
        lastCueID = cue.id
        present(cue)
    }

    private func present(_ cue: MascotCue) {
        let panel = ensurePanel()
        let geometry = Self.notchGeometry()
        state.notchWidth = geometry.notchWidth
        state.notchHeight = geometry.notchHeight
        state.hasHardwareNotch = geometry.hasHardwareNotch

        position(panel: panel, geometry: geometry)
        panel.orderFrontRegardless()

        hideTask?.cancel()

        let alreadyVisible = state.isPresented
        if alreadyVisible {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                state.character = cue.character
                state.mood = cue.mood
                state.cueToken = cue.id
            }
        } else {
            state.character = cue.character
            state.mood = cue.mood
            state.cueToken = cue.id
            state.isPresented = false
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(16))
                guard let self, self.lastCueID == cue.id else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
                    self.state.isPresented = true
                }
            }
        }

        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(cue.duration))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeIn(duration: 0.22)) {
                self.state.isPresented = false
            }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, !self.state.isPresented else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func dismissImmediately() {
        lastCueID = nil
        hideTask?.cancel()
        withAnimation(.easeIn(duration: 0.18)) {
            state.isPresented = false
        }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self, !self.state.isPresented else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.colorSpace = .deviceRGB
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]

        let rootView = NotchMascotStageView(state: state)
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.panelHeight)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        self.panel = panel
        return panel
    }

    private func positionPanelIfVisible() {
        guard let panel, panel.isVisible else { return }
        let geometry = Self.notchGeometry()
        state.notchWidth = geometry.notchWidth
        state.notchHeight = geometry.notchHeight
        state.hasHardwareNotch = geometry.hasHardwareNotch
        position(panel: panel, geometry: geometry)
    }

    private func position(panel: NSPanel, geometry: NotchGeometry) {
        let origin = NSPoint(
            x: round(geometry.centerX - Self.panelWidth / 2),
            y: round(geometry.topY - Self.panelHeight)
        )
        panel.setFrameOrigin(origin)
    }

    private struct NotchGeometry {
        let centerX: CGFloat
        let topY: CGFloat
        let notchWidth: CGFloat
        let notchHeight: CGFloat
        let hasHardwareNotch: Bool
    }

    private static func notchGeometry() -> NotchGeometry {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else {
            return NotchGeometry(centerX: 720, topY: 900, notchWidth: 178, notchHeight: 32, hasHardwareNotch: false)
        }

        if screen.safeAreaInsets.top > 0 {
            let gap: CGFloat
            let centerX: CGFloat
            if let leftArea = screen.auxiliaryTopLeftArea,
               let rightArea = screen.auxiliaryTopRightArea {
                gap = max(150, rightArea.minX - leftArea.maxX)
                centerX = (leftArea.maxX + rightArea.minX) / 2
            } else {
                gap = 180
                centerX = screen.frame.midX
            }
            return NotchGeometry(
                centerX: centerX,
                topY: screen.frame.maxY,
                notchWidth: min(210, max(156, gap)),
                notchHeight: min(40, max(28, screen.safeAreaInsets.top)),
                hasHardwareNotch: true
            )
        }

        return NotchGeometry(
            centerX: screen.frame.midX,
            topY: screen.frame.maxY,
            notchWidth: 176,
            notchHeight: 10,
            hasHardwareNotch: false
        )
    }
}

@MainActor
@Observable
private final class MascotStageState {
    var character: MascotCharacter = .blinky
    var mood: MascotMood = .curiousPeek
    var cueToken: UUID = UUID()
    var isPresented = false
    var notchWidth: CGFloat = 179
    var notchHeight: CGFloat = 32
    var hasHardwareNotch = true
}

// MARK: - SwiftUI Notch Mascot Stage

private struct NotchMascotStageView: View {
    let state: MascotStageState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let dropHeight: CGFloat = 60
    private let topFillet: CGFloat = 6

    private var openHeight: CGFloat {
        state.notchHeight + dropHeight
    }

    private var closedHeight: CGFloat {
        state.hasHardwareNotch ? state.notchHeight : 0
    }

    var body: some View {
        let currentHeight = state.isPresented ? openHeight : closedHeight

        ZStack(alignment: .top) {
            SeamlessNotchShape(topFillet: topFillet, bottomRadius: 18)
                .fill(deviceBlack)
                .frame(width: state.notchWidth + topFillet * 2, height: max(0, currentHeight))
                .overlay(alignment: .bottom) {
                    MascotCharacterStage(
                        character: state.character,
                        mood: state.mood,
                        cueToken: state.cueToken,
                        contentWidth: state.notchWidth,
                        reduceMotion: reduceMotion
                    )
                    .frame(width: state.notchWidth, height: dropHeight)
                    .opacity(state.isPresented ? 1 : 0)
                }
                .clipShape(SeamlessNotchShape(topFillet: topFillet, bottomRadius: 18))
                .opacity(state.hasHardwareNotch ? 1 : (state.isPresented ? 1 : 0))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Reusable Onboarding / Settings Thumbnail

struct MascotThumbnailView: View {
    let character: MascotCharacter

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(deviceBlack)
            MascotFaceArtwork(
                character: character,
                mood: .curiousPeek,
                accentColor: defaultAccent(for: character),
                gazeX: 0,
                gazeY: 0,
                isBlinking: false,
                pulseGlow: true,
                headTilt: 0,
                waveAngle: -10,
                bounceY: 0
            )
            .scaleEffect(0.76)
        }
        .frame(width: 68, height: 42)
    }

    private func defaultAccent(for character: MascotCharacter) -> Color {
        switch character {
        case .blinky: return Theme.teal
        case .mochi: return Color(red: 1.0, green: 0.48, blue: 0.68)
        case .pip: return Color(red: 0.98, green: 0.74, blue: 0.24)
        case .boba: return Color(red: 0.34, green: 0.92, blue: 0.78)
        case .astro: return Color(red: 0.42, green: 0.66, blue: 1.0)
        }
    }
}

// MARK: - Animated Mascot Stage

private struct MascotCharacterStage: View {
    let character: MascotCharacter
    let mood: MascotMood
    let cueToken: UUID
    let contentWidth: CGFloat
    let reduceMotion: Bool

    @State private var gazeX: CGFloat = 0
    @State private var gazeY: CGFloat = 0
    @State private var isBlinking = false
    @State private var bounceY: CGFloat = 0
    @State private var headTilt: Double = 0
    @State private var waveAngle: Double = -14
    @State private var steamPhase: CGFloat = 0
    @State private var pulseGlow = false
    @State private var zzzOffset: CGFloat = 0

    private var accentColor: Color {
        switch mood {
        case .caffeinated: return .orange
        case .happyConfirmed: return Color(red: 0.14, green: 0.85, blue: 0.58)
        case .noAttention: return Color(red: 0.65, green: 0.72, blue: 0.85)
        case .tooDark: return Color(red: 0.98, green: 0.78, blue: 0.28)
        case .sleepyZzz: return Color(red: 0.54, green: 0.64, blue: 0.96)
        case .peekingCheck, .curiousPeek, .waving:
            switch character {
            case .blinky: return Theme.teal
            case .mochi: return Color(red: 1.0, green: 0.48, blue: 0.68)
            case .pip: return Color(red: 0.98, green: 0.74, blue: 0.24)
            case .boba: return Color(red: 0.34, green: 0.92, blue: 0.78)
            case .astro: return Color(red: 0.42, green: 0.66, blue: 1.0)
            }
        }
    }

    var body: some View {
        ZStack(alignment: .center) {
            VStack(spacing: 4) {
                MascotFaceArtwork(
                    character: character,
                    mood: mood,
                    accentColor: accentColor,
                    gazeX: gazeX,
                    gazeY: gazeY,
                    isBlinking: isBlinking,
                    pulseGlow: pulseGlow,
                    headTilt: headTilt,
                    waveAngle: waveAngle,
                    bounceY: bounceY
                )
                .offset(y: bounceY)
                .rotationEffect(.degrees(headTilt))

                moodFooter
            }
            .padding(.bottom, 5)

            sideAccessories
        }
        .frame(width: contentWidth, height: 60)
        .task(id: cueToken) {
            await runAnimationScript()
        }
    }

    @ViewBuilder
    private var moodFooter: some View {
        switch mood {
        case .peekingCheck:
            HStack(spacing: 4) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 5, height: 5)
                    .opacity(pulseGlow ? 1 : 0.35)
                Text(mood.title)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.84))
            }

        case .happyConfirmed, .noAttention, .waving:
            Text(mood.title)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(accentColor)

        case .tooDark:
            HStack(spacing: 3) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(accentColor)
                Text(mood.title)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(accentColor)
            }

        case .caffeinated(let badge):
            HStack(spacing: 4) {
                ZStack {
                    SteamWisp()
                        .stroke(Color.orange.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                        .frame(width: 6, height: 6)
                        .offset(y: -7 - steamPhase * 3.5)
                        .opacity(Double(1.0 - steamPhase * 0.55))

                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.orange)
                }

                Text(badge ?? "Wired!")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.orange)
            }

        case .sleepyZzz:
            Text(mood.title)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .foregroundStyle(accentColor.opacity(0.9))

        case .curiousPeek:
            Text(character.name)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.68))
        }
    }

    @ViewBuilder
    private var sideAccessories: some View {
        switch mood {
        case .noAttention:
            Text("?")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(accentColor)
                .rotationEffect(.degrees(headTilt * 1.4))
                .offset(x: 42, y: -12)

        case .sleepyZzz:
            ZStack {
                Text("z")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(accentColor.opacity(0.85))
                    .offset(x: 36, y: -6 - zzzOffset * 10)
                    .opacity(Double(1 - zzzOffset * 0.6))
                Text("Z")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(accentColor)
                    .offset(x: 44, y: -13 - zzzOffset * 12)
                    .opacity(Double(1 - zzzOffset * 0.7))
            }

        case .waving:
            Capsule()
                .fill(accentColor.opacity(0.24))
                .overlay(Capsule().strokeBorder(accentColor.opacity(0.9), lineWidth: 1))
                .frame(width: 14, height: 8)
                .rotationEffect(.degrees(waveAngle), anchor: .leading)
                .offset(x: 46, y: -2)

        default:
            EmptyView()
        }
    }

    private func runAnimationScript() async {
        gazeX = 0
        gazeY = 0
        isBlinking = false
        bounceY = 0
        headTilt = 0
        steamPhase = 0
        zzzOffset = 0
        pulseGlow = false

        guard !reduceMotion else { return }

        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            pulseGlow = true
        }

        switch mood {
        case .peekingCheck:
            withAnimation(.easeOut(duration: 0.22)) { bounceY = 2 }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.28)) { gazeX = -3.8; headTilt = -4 }
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.34)) { gazeX = 3.8; headTilt = 4 }
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                gazeX = 0
                headTilt = 0
                bounceY = 0
            }
            try? await Task.sleep(for: .milliseconds(260))
            await blinkOnce()

        case .happyConfirmed:
            withAnimation(.spring(response: 0.28, dampingFraction: 0.5)) {
                bounceY = -3.5
            }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.7)) {
                bounceY = 0
            }

        case .noAttention:
            withAnimation(.spring(response: 0.34, dampingFraction: 0.65)) {
                headTilt = 10
                gazeX = 2.5
            }

        case .tooDark:
            withAnimation(.easeInOut(duration: 0.4).repeatForever(autoreverses: true)) {
                gazeX = -2
            }

        case .caffeinated:
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                steamPhase = 1
            }
            withAnimation(.spring(response: 0.26, dampingFraction: 0.45).repeatCount(3, autoreverses: true)) {
                bounceY = -2.5
            }

        case .sleepyZzz:
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) {
                zzzOffset = 1
            }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                headTilt = -5
                bounceY = 1.5
            }

        case .curiousPeek:
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) { gazeX = -3.2 }
            try? await Task.sleep(for: .milliseconds(420))
            await blinkOnce()
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) { gazeX = 3.2 }
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { gazeX = 0 }
            await blinkOnce()

        case .waving:
            withAnimation(.easeInOut(duration: 0.22).repeatForever(autoreverses: true)) {
                waveAngle = 22
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) {
                headTilt = -5
            }
            try? await Task.sleep(for: .milliseconds(450))
            await blinkOnce()
        }
    }

    private func blinkOnce() async {
        guard !Task.isCancelled else { return }
        withAnimation(.easeIn(duration: 0.06)) { isBlinking = true }
        try? await Task.sleep(for: .milliseconds(95))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.12)) { isBlinking = false }
    }
}

// MARK: - 5 Distinct Mascot Characters

private struct MascotFaceArtwork: View {
    let character: MascotCharacter
    let mood: MascotMood
    let accentColor: Color
    let gazeX: CGFloat
    let gazeY: CGFloat
    let isBlinking: Bool
    let pulseGlow: Bool
    let headTilt: Double
    let waveAngle: Double
    let bounceY: CGFloat

    var body: some View {
        switch character {
        case .blinky:
            blinkyFace
        case .mochi:
            mochiCatFace
        case .pip:
            pipOwlFace
        case .boba:
            bobaGhostFace
        case .astro:
            astroPixelFace
        }
    }

    // 1. Blinky (Bot)
    private var blinkyFace: some View {
        VStack(spacing: 3) {
            HStack(spacing: 14) {
                orbEye(isLeft: true, width: 12.5, height: 13.5, cornerRadius: 6.25)
                orbEye(isLeft: false, width: 12.5, height: 13.5, cornerRadius: 6.25)
            }
            .offset(x: gazeX, y: gazeY)

            HStack(spacing: 14) {
                Circle()
                    .fill(cheekColor.opacity(0.45))
                    .frame(width: 7, height: 4)
                mouthShape
                Circle()
                    .fill(cheekColor.opacity(0.45))
                    .frame(width: 7, height: 4)
            }
        }
    }

    // 2. Mochi (Cat)
    private var mochiCatFace: some View {
        VStack(spacing: 1) {
            // Subtle inner-notch glowing cat ears
            HStack(spacing: 28) {
                CatEarOutlineShape()
                    .stroke(accentColor.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    .frame(width: 9, height: 7)
                    .rotationEffect(.degrees(-10))
                CatEarOutlineShape()
                    .stroke(accentColor.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    .frame(width: 9, height: 7)
                    .rotationEffect(.degrees(10))
            }

            HStack(spacing: 15) {
                catEye(isLeft: true)
                catEye(isLeft: false)
            }
            .offset(x: gazeX, y: gazeY)

            HStack(spacing: 5) {
                whiskers(flipped: false)
                CatMouthShape()
                    .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                    .frame(width: 11, height: 4)
                whiskers(flipped: true)
            }
            .padding(.top, 1)
        }
    }

    @ViewBuilder
    private func catEye(isLeft: Bool) -> some View {
        switch mood {
        case .happyConfirmed:
            HappyArcEye(color: accentColor).frame(width: 14, height: 8)
        case .sleepyZzz:
            SleepyClosedEye(color: accentColor).frame(width: 13, height: 6)
        case .noAttention where !isLeft:
            SquintEye(color: accentColor).frame(width: 13, height: 6.5)
        default:
            ZStack {
                Circle()
                    .fill(accentColor)
                    .frame(width: 12, height: 12)
                // Vertical kitty slit pupil
                Capsule()
                    .fill(deviceBlack)
                    .frame(width: mood == .tooDark ? 6.5 : 3.2, height: 9.5)
                    .offset(x: gazeX * 0.45, y: gazeY * 0.45)
                Circle()
                    .fill(Color.white.opacity(0.95))
                    .frame(width: 3, height: 3)
                    .offset(x: -2.2 + gazeX * 0.2, y: -2.5)
            }
            .scaleEffect(x: 1, y: isBlinking ? 0.08 : 1)
        }
    }

    private func whiskers(flipped: Bool) -> some View {
        VStack(spacing: 2) {
            Capsule()
                .fill(accentColor.opacity(0.45))
                .frame(width: 8, height: 1)
                .rotationEffect(.degrees(flipped ? -8 : 8))
            Capsule()
                .fill(accentColor.opacity(0.45))
                .frame(width: 8, height: 1)
                .rotationEffect(.degrees(flipped ? 8 : -8))
        }
    }

    // 3. Pip (Night Owl)
    private var pipOwlFace: some View {
        VStack(spacing: 1) {
            // Feather brow V-tuft
            HStack(spacing: 22) {
                Capsule()
                    .fill(accentColor.opacity(0.8))
                    .frame(width: 8, height: 2)
                    .rotationEffect(.degrees(mood == .noAttention ? -16 : 16))
                Capsule()
                    .fill(accentColor.opacity(0.8))
                    .frame(width: 8, height: 2)
                    .rotationEffect(.degrees(mood == .noAttention ? 6 : -16))
            }

            ZStack(alignment: .bottom) {
                HStack(spacing: 4) {
                    owlEye(isLeft: true)
                    owlEye(isLeft: false)
                }
                .offset(x: gazeX, y: gazeY)

                // Cute triangular owl beak
                OwlBeakShape()
                    .fill(Color(red: 1.0, green: 0.68, blue: 0.22))
                    .frame(width: 7, height: 6)
                    .offset(y: 3)
            }
            .padding(.bottom, 3)
        }
    }

    @ViewBuilder
    private func owlEye(isLeft: Bool) -> some View {
        switch mood {
        case .happyConfirmed:
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.5), lineWidth: 1.6)
                    .frame(width: 16, height: 16)
                HappyArcEye(color: accentColor).frame(width: 10, height: 6)
            }
        case .sleepyZzz:
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.4), lineWidth: 1.5)
                    .frame(width: 16, height: 16)
                SleepyClosedEye(color: accentColor).frame(width: 10, height: 5)
            }
        case .noAttention where !isLeft:
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 16, height: 16)
                SquintEye(color: accentColor).frame(width: 10, height: 5)
            }
        default:
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.75), lineWidth: 1.8)
                    .frame(width: 16, height: 16)
                Circle()
                    .fill(accentColor)
                    .frame(width: 11, height: 11)
                Circle()
                    .fill(deviceBlack)
                    .frame(width: mood == .tooDark ? 7 : 5, height: mood == .tooDark ? 7 : 5)
                    .offset(x: gazeX * 0.4, y: gazeY * 0.4)
                Circle()
                    .fill(Color.white)
                    .frame(width: 2.8, height: 2.8)
                    .offset(x: -1.8 + gazeX * 0.2, y: -1.8)
            }
            .scaleEffect(x: 1, y: isBlinking ? 0.1 : 1)
        }
    }

    // 4. Boba (Cozy Ghost)
    private var bobaGhostFace: some View {
        ZStack {
            GhostBodyShape()
                .fill(accentColor.opacity(0.92))
                .frame(width: 34, height: 29)
                .offset(y: pulseGlow ? -1 : 1)

            VStack(spacing: 3) {
                HStack(spacing: 9) {
                    ghostEye(isLeft: true)
                    ghostEye(isLeft: false)
                }
                .offset(x: gazeX * 0.65, y: gazeY * 0.65)

                Group {
                    switch mood {
                    case .happyConfirmed, .waving, .caffeinated:
                        TinySmileShape()
                            .stroke(deviceBlack, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                            .frame(width: 7, height: 3.5)
                    case .sleepyZzz:
                        Capsule().fill(deviceBlack).frame(width: 5, height: 1.6)
                    default:
                        Circle().fill(deviceBlack).frame(width: 4, height: 4)
                    }
                }
            }
            .offset(y: (pulseGlow ? -1 : 1) - 1)
        }
    }

    @ViewBuilder
    private func ghostEye(isLeft: Bool) -> some View {
        switch mood {
        case .happyConfirmed:
            HappyArcEye(color: deviceBlack).frame(width: 7.5, height: 4.5)
        case .sleepyZzz:
            SleepyClosedEye(color: deviceBlack).frame(width: 7, height: 3.5)
        case .noAttention where !isLeft:
            SquintEye(color: deviceBlack).frame(width: 7, height: 4)
        default:
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(deviceBlack)
                    .frame(width: 5, height: 6.5)
                Circle()
                    .fill(Color.white)
                    .frame(width: 2, height: 2)
                    .offset(x: 1, y: 1)
            }
            .scaleEffect(x: 1, y: isBlinking ? 0.12 : 1)
        }
    }

    // 5. Astro (Pixel Visor Bot)
    private var astroPixelFace: some View {
        VStack(spacing: 3) {
            // Glowing pixel antenna pip
            RoundedRectangle(cornerRadius: 1)
                .fill(accentColor)
                .frame(width: 4, height: 3)
                .opacity(pulseGlow ? 1 : 0.45)

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(accentColor.opacity(0.65), lineWidth: 1.3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(deviceBlack)
                )
                .frame(width: 50, height: 22)
                .overlay {
                    VStack(spacing: 3) {
                        HStack(spacing: 12) {
                            pixelEye(isLeft: true)
                            pixelEye(isLeft: false)
                        }
                        .offset(x: gazeX * 0.7, y: gazeY * 0.6)

                        HStack(spacing: 2) {
                            ForEach(0..<4, id: \.self) { idx in
                                Rectangle()
                                    .fill(accentColor.opacity(idx == 1 || idx == 2 ? 0.9 : 0.45))
                                    .frame(width: 3, height: (isCaffeinated && idx.isMultiple(of: 2)) ? 3.5 : 2)
                            }
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private func pixelEye(isLeft: Bool) -> some View {
        switch mood {
        case .happyConfirmed:
            HappyArcEye(color: accentColor).frame(width: 10, height: 6)
        case .sleepyZzz:
            Rectangle().fill(accentColor).frame(width: 9, height: 2.2)
        case .noAttention where !isLeft:
            Rectangle().fill(accentColor).frame(width: 8, height: 2.5)
        default:
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accentColor)
                .frame(width: 8, height: mood == .tooDark ? 9.5 : 8)
                .overlay(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.9))
                        .frame(width: 2.5, height: 2.5)
                        .offset(x: 1, y: 1)
                }
                .scaleEffect(x: 1, y: isBlinking ? 0.14 : 1)
        }
    }

    private var isCaffeinated: Bool {
        if case .caffeinated = mood { return true }
        return false
    }

    // Shared helpers
    @ViewBuilder
    private func orbEye(isLeft: Bool, width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> some View {
        switch mood {
        case .happyConfirmed:
            HappyArcEye(color: accentColor).frame(width: 15, height: 9)
        case .sleepyZzz:
            SleepyClosedEye(color: accentColor).frame(width: 14, height: 7)
        case .noAttention where !isLeft:
            SquintEye(color: accentColor).frame(width: 14, height: 7)
        default:
            let eyeH: CGFloat = isCaffeinated ? height + 1 : (mood == .tooDark ? height + 0.5 : height)
            let pupilScale: CGFloat = mood == .tooDark ? 0.68 : (isCaffeinated ? 0.34 : 0.44)
            let sparkly = isCaffeinated

            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(accentColor)
                    .frame(width: width, height: eyeH)

                Circle()
                    .fill(deviceBlack)
                    .frame(width: width * pupilScale, height: width * pupilScale)
                    .offset(x: gazeX * 0.45, y: gazeY * 0.45)

                Circle()
                    .fill(Color.white.opacity(0.95))
                    .frame(width: sparkly ? 4.2 : 3.4, height: sparkly ? 4.2 : 3.4)
                    .offset(x: -2.1 + gazeX * 0.25, y: -2.6 + gazeY * 0.25)

                if sparkly {
                    Circle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2.1, height: 2.1)
                        .offset(x: 2.4, y: 2.2)
                }
            }
            .scaleEffect(x: 1, y: isBlinking ? 0.09 : 1)
        }
    }

    @ViewBuilder
    private var mouthShape: some View {
        switch mood {
        case .happyConfirmed, .waving, .caffeinated:
            TinySmileShape()
                .stroke(Color.white.opacity(0.88), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .frame(width: 8, height: 4)
        case .noAttention, .tooDark:
            Circle()
                .stroke(Color.white.opacity(0.75), lineWidth: 1.3)
                .frame(width: 4.5, height: 4.5)
        case .sleepyZzz:
            Capsule()
                .fill(Color.white.opacity(0.48))
                .frame(width: 5, height: 1.8)
        case .peekingCheck, .curiousPeek:
            Capsule()
                .fill(Color.white.opacity(0.78))
                .frame(width: 6, height: 2)
        }
    }

    private var cheekColor: Color {
        switch mood {
        case .caffeinated: return .orange
        case .happyConfirmed, .waving: return Color(red: 1.0, green: 0.45, blue: 0.58)
        default: return accentColor
        }
    }
}

// MARK: - Seamless Apple-Notch Silhouette & Character Shapes

private struct SeamlessNotchShape: Shape {
    let topFillet: CGFloat
    let bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        guard rect.width > 1, rect.height > 1 else { return Path() }
        let f = min(topFillet, rect.width * 0.15, rect.height * 0.4)
        let r = min(bottomRadius, (rect.width - f * 2) / 2, max(0, (rect.height - f) / 2))

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))

        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - f, y: rect.minY + f),
            control: CGPoint(x: rect.maxX - f, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - f, y: rect.maxY - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - f - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX - f, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + f + r, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + f, y: rect.maxY - r),
            control: CGPoint(x: rect.minX + f, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + f, y: rect.minY + f))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.minX + f, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

private struct CatEarOutlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

private struct CatMouthShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY + 1),
            control: CGPoint(x: rect.width * 0.25, y: rect.maxY)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.width * 0.75, y: rect.maxY)
        )
        return p
    }
}

private struct OwlBeakShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct GhostBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = rect.width / 2
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY - 3))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 3))
        // Scalloped ghost hem (3 soft waves)
        let w = rect.width / 3
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - w, y: rect.maxY - 3),
            control: CGPoint(x: rect.maxX - w * 0.5, y: rect.maxY + 2)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + w, y: rect.maxY - 3),
            control: CGPoint(x: rect.midX, y: rect.maxY - 6)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - 3),
            control: CGPoint(x: rect.minX + w * 0.5, y: rect.maxY + 2)
        )
        p.closeSubpath()
        return p
    }
}

private struct HappyArcEye: Shape {
    let color: Color

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 1))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 1, y: rect.maxY - 1),
            control: CGPoint(x: rect.midX, y: rect.minY - 2)
        )
        return p
    }
}

extension HappyArcEye: View {
    var body: some View {
        self.stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }
}

private struct SleepyClosedEye: Shape {
    let color: Color

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 1, y: rect.minY + 1))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 1, y: rect.minY + 1),
            control: CGPoint(x: rect.midX, y: rect.maxY + 1)
        )
        return p
    }
}

extension SleepyClosedEye: View {
    var body: some View {
        self.stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }
}

private struct SquintEye: Shape {
    let color: Color

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 2))
        p.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + 1, y: rect.minY + 2))
        return p
    }
}

extension SquintEye: View {
    var body: some View {
        self.stroke(color, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
    }
}

private struct TinySmileShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + 1))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + 1),
            control: CGPoint(x: rect.midX, y: rect.maxY + 1)
        )
        return p
    }
}

private struct SteamWisp: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX - 1.5, y: rect.maxY))
        p.addCurve(
            to: CGPoint(x: rect.midX + 1.5, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.midY + 1),
            control2: CGPoint(x: rect.maxX, y: rect.midY - 1)
        )
        return p
    }
}
