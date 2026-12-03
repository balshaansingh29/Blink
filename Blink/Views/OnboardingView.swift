//
//  OnboardingView.swift
//  Blink
//
//  First-launch welcome flow: Welcome → How it works → Camera → Tune → Mascot → Ready.
//  Hosted in its own window by OnboardingWindowController.
//

import AVFoundation
import SwiftUI

struct OnboardingView: View {
    @Bindable var controller: AttentionController
    var onFinish: () -> Void

    @State private var step: Step = .welcome
    @State private var movingForward = true

    enum Step: Int, CaseIterable {
        case welcome, howItWorks, camera, tune, mascot, ready
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page(for: step)
                    .id(step)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 48)
            .padding(.top, 36)
            .clipped()

            footer
        }
        .frame(width: 640, height: 560)
        .background(backgroundView)
    }

    // MARK: Pages

    @ViewBuilder
    private func page(for step: Step) -> some View {
        switch step {
        case .welcome: WelcomePage()
        case .howItWorks: HowItWorksPage(controller: controller)
        case .camera: CameraPage(controller: controller)
        case .tune: TunePage(controller: controller)
        case .mascot: MascotPage(controller: controller)
        case .ready: ReadyPage(controller: controller)
        }
    }

    private var pageTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: movingForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: movingForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item == step ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.15)))
                        .frame(width: item == step ? 22 : 7, height: 7)
                }
            }
            .animation(.snappy, value: step)
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")

            Spacer()

            if step != .welcome {
                Button("Back") { go(by: -1) }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }

            Button {
                primaryAction()
            } label: {
                Text(primaryTitle)
                    .frame(minWidth: 120)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Get Started"
        case .camera: return controller.cameraAuthorization == .authorized ? "Continue" : "Skip for Now"
        case .ready: return "Start Using Blink"
        default: return "Continue"
        }
    }

    private func primaryAction() {
        if step == .ready {
            controller.completeOnboarding()
            onFinish()
        } else {
            go(by: 1)
        }
    }

    private func go(by offset: Int) {
        guard let next = Step(rawValue: step.rawValue + offset) else { return }
        movingForward = offset > 0
        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) {
            step = next
        }
    }

    private var backgroundView: some View {
        ZStack(alignment: .top) {
            Color(nsColor: .windowBackgroundColor)
            Theme.gradient
                .opacity(0.16)
                .frame(height: 320)
                .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea()
    }
}

// MARK: - Shared page chrome

private struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
        }
    }
}

// MARK: - 1. Welcome

private struct WelcomePage: View {
    var body: some View {
        VStack(spacing: 26) {
            Spacer(minLength: 0)
            BlinkEyeMark(size: 124)
            PageHeader(
                title: "Welcome to Blink",
                subtitle: "Your screen stays on while you're looking at it, and sleeps when you're not. Like Attention Aware on iPhone, now on your Mac."
            )
            HStack(spacing: 10) {
                Chip(symbol: "cpu", text: "On-device")
                Chip(symbol: "leaf", text: "Ultra-low power")
                Chip(symbol: "lock.shield", text: "Private by design")
            }
            Spacer(minLength: 0)
        }
    }
}

private struct Chip: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }
}

// MARK: - 2. How it works

private struct HowItWorksPage: View {
    let controller: AttentionController

    var body: some View {
        VStack(spacing: 28) {
            PageHeader(
                title: "How Blink works",
                subtitle: "Designed to use your camera as little as possible."
            )
            VStack(alignment: .leading, spacing: 20) {
                FeatureRow(
                    symbol: "keyboard",
                    title: "While you type, Blink rests",
                    message: "As long as you're using the keyboard or trackpad, the camera stays completely off."
                )
                if controller.detectionMode == .beforeSleep {
                    FeatureRow(
                        symbol: "camera.aperture",
                        title: "One glance, just before sleep",
                        message: "Shortly before your Mac would dim and sleep the display, Blink takes a single tiny burst and turns the camera straight off. The camera light flashes about once per sleep timeout, not constantly."
                    )
                    FeatureRow(
                        symbol: "moon.zzz",
                        title: controller.detectionTarget == .person
                            ? "Nearby? Your screen stays on"
                            : "Looking? Your screen stays on",
                        message: controller.detectionTarget == .person
                            ? "If someone is visible, Blink restarts the sleep timer. If not, your Mac dims and sleeps exactly as it normally would."
                            : "If you're facing the screen, Blink restarts the sleep timer. If not, your Mac dims and sleeps exactly as it normally would."
                    )
                } else {
                    FeatureRow(
                        symbol: "camera.aperture",
                        title: "A quick glance when you're idle",
                        message: "After \(Int(controller.idleThreshold)) s without input, Blink takes one tiny burst every \(Int(controller.pollInterval)) s and turns the camera straight back off."
                    )
                    FeatureRow(
                        symbol: "moon.zzz",
                        title: controller.detectionTarget == .person
                            ? "Step away and it lets go"
                            : "Look away and it lets go",
                        message: controller.detectionTarget == .person
                            ? "Once you're gone for \(Int(controller.gracePeriod)) s, your Mac dims and sleeps exactly as it normally would."
                            : "Look away for \(Int(controller.gracePeriod)) s and your Mac dims and sleeps exactly as it normally would."
                    )
                }
            }
            .frame(maxWidth: 480)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 3. Camera permission

private struct CameraPage: View {
    @Bindable var controller: AttentionController

    var body: some View {
        VStack(spacing: 18) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "web.camera")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(Theme.gradient)
                    .frame(width: 80, height: 80)
                    .background(Theme.teal.opacity(0.12), in: Circle())
                badge
                    .offset(x: 4, y: 4)
            }
            .animation(.snappy, value: controller.cameraAuthorization)

            PageHeader(
                title: "Allow camera access",
                subtitle: "Blink checks only after you've stopped typing, and only for a split second."
            )

            VStack(alignment: .leading, spacing: 10) {
                PrivacyPoint(text: "Frames are analysed on-device by Apple's Vision framework")
                PrivacyPoint(text: "Nothing is ever saved, recorded or sent anywhere")
                PrivacyPoint(text: "The camera light only comes on for a moment during a check")
            }

            action
                .frame(height: 44)

            if controller.cameraCatalog.options.count > 1 {
                CameraPicker(controller: controller)
                    .frame(maxWidth: 380)
            }

            Spacer(minLength: 0)
        }
        // Pick up a decision made in the system prompt or in System Settings.
        .task {
            while !Task.isCancelled {
                controller.refreshCameraAuthorization()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        switch controller.cameraAuthorization {
        case .authorized:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(Color.white, Color.green)
        case .denied, .restricted:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(Color.white, Color.orange)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var action: some View {
        switch controller.cameraAuthorization {
        case .authorized:
            Label("Camera access granted", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(Color.green)
        case .denied, .restricted:
            VStack(spacing: 6) {
                Button("Open System Settings…") {
                    controller.openCameraPrivacySettings()
                }
                .controlSize(.large)
                Text("Turn on Blink under Privacy & Security › Camera.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        default:
            Button {
                controller.requestCameraAccess()
            } label: {
                Label("Allow Camera Access", systemImage: "camera")
                    .frame(minWidth: 200)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

private struct PrivacyPoint: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.teal)
        }
        .font(.callout)
    }
}

// MARK: - 4. Tune

private struct TunePage: View {
    @Bindable var controller: AttentionController

    var body: some View {
        VStack(spacing: 16) {
            PageHeader(
                title: "When should Blink look?",
                subtitle: "Before sleep keeps the camera light quiet. You can change any of this in Settings anytime."
            )

            HStack(spacing: 12) {
                ForEach(DetectionMode.allCases) { mode in
                    ModeCard(mode: mode, isSelected: controller.detectionMode == mode) {
                        controller.detectionMode = mode
                    }
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What to detect")
                        .font(.headline)
                    Text(controller.detectionTarget == .person
                         ? "Keep awake whenever any person is visible — no need to look at the screen."
                         : "Keep awake only while your face is turned toward the screen.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Picker("", selection: $controller.detectionTarget) {
                    ForEach(DetectionTarget.allCases) { target in
                        Text(target.shortTitle).tag(target)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(spacing: 12) {
                Toggle(isOn: $controller.pauseOnLowPower) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Save battery automatically")
                            .font(.headline)
                        Text("Pause in Low Power Mode or below \(AttentionController.lowBatteryThreshold)% battery.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: $controller.pauseOnBattery) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Disable on battery")
                            .font(.headline)
                        Text("Only run while your Mac is plugged in.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Spacer(minLength: 0)
        }
    }
}


// MARK: - 5. Mascot

private struct MascotPage: View {
    @Bindable var controller: AttentionController

    var body: some View {
        VStack(spacing: 14) {
            PageHeader(
                title: "Meet your notch buddy",
                subtitle: "A tiny companion can peek from your notch when you\u{2019}re inactive \u{2014} on checks, Keep Awake, and idle moments."
            )

            VStack(spacing: 12) {
                Toggle(isOn: $controller.showNotchMascot.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show notch mascot")
                            .font(.headline)
                        Text("Appears only during inactivity. Change or turn off anytime in Settings.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                if controller.showNotchMascot {
                    Divider()

                    Toggle(isOn: $controller.mascotOnlyWhenPeekingOrCaffeinated) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Only when peeking or caffeinated")
                                .font(.subheadline.weight(.semibold))
                            Text("Hide unprompted idle peeks — show only on camera checks and Keep Awake.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Choose your buddy")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            ForEach(MascotCharacter.allCases) { character in
                                MascotOptionCard(
                                    character: character,
                                    isSelected: controller.selectedMascot == character
                                ) {
                                    controller.selectedMascot = character
                                    controller.previewMascot(.waving, duration: 2.0)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            Text("Preview in notch:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Peek Check") {
                                controller.previewMascot(.peekingCheck, duration: 2.4)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Caffeinated") {
                                controller.previewMascot(.caffeinated("15m"), duration: 2.4)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Sleepy") {
                                controller.previewMascot(.sleepyZzz, duration: 2.2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Spacer()
                        }
                        .padding(.top, 2)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: controller.showNotchMascot)

            Spacer(minLength: 0)
        }
    }
}

private struct MascotOptionCard: View {
    let character: MascotCharacter
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                MascotThumbnailView(character: character)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    )

                VStack(spacing: 1) {
                    Text(character.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(character.tagline)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Theme.teal.opacity(0.11) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Theme.teal : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.8 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 6. Ready

private struct ReadyPage: View {
    let controller: AttentionController

    var body: some View {
        VStack(spacing: 22) {
            MenuBarIllustration()

            PageHeader(
                title: "You're all set",
                subtitle: "Blink lives in your menu bar. Click the eye to check status, pause, or open Settings."
            )

            HStack(spacing: 16) {
                Legend(symbol: "eye.fill", text: "Keeping on", color: .green)
                Legend(symbol: "eye", text: "Watching", color: Theme.teal)
                Legend(symbol: "cup.and.saucer.fill", text: "Keep Awake", color: .orange)
                Legend(symbol: "eye.slash", text: "Paused", color: Color.secondary)
            }

            Toggle("Open Blink when I log in", isOn: Binding(
                get: { controller.launchAtLogin },
                set: { controller.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.checkbox)

            if let error = controller.launchAtLoginError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.orange)
            }

            Spacer(minLength: 0)
        }
    }
}

private struct Legend: View {
    let symbol: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// A miniature menu bar with Blink's icon highlighted.
private struct MenuBarIllustration: View {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Spacer()
            Image(systemName: "wifi")
            Image(systemName: "battery.75")
            ZStack {
                Circle()
                    .stroke(Theme.teal.opacity(pulse ? 0 : 0.6), lineWidth: 2)
                    .frame(width: pulse ? 40 : 22, height: pulse ? 40 : 22)
                Image(systemName: "eye.fill")
                    .foregroundStyle(Theme.teal)
            }
            .frame(width: 24)
            Image(systemName: "magnifyingglass")
            Text(Date.now, format: .dateTime.weekday(.abbreviated).hour().minute())
                .monospacedDigit()
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(width: 400, height: 30)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
        .accessibilityHidden(true)
    }
}
