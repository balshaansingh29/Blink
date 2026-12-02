//
//  Components.swift
//  Blink
//
//  Brand theme and reusable views shared by onboarding and Settings.
//

import SwiftUI

// MARK: - Theme

enum Theme {
    static var teal: Color { Color(red: 0.16, green: 0.74, blue: 0.72) }
    static var indigo: Color { Color(red: 0.35, green: 0.38, blue: 0.94) }

    static var gradient: LinearGradient {
        LinearGradient(colors: [teal, indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension StatusKind {
    var color: Color {
        switch self {
        case .holding: return .green
        case .monitoring: return Theme.teal
        case .paused: return Color.secondary
        case .warning: return .orange
        }
    }
}

// MARK: - Brand mark

/// The Blink app mark: a gradient squircle with an eye that blinks now and then.
struct BlinkEyeMark: View {
    var size: CGFloat = 96
    var symbol: String = "eye.fill"
    var blinks = true

    @State private var isClosed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        shape
            .fill(Theme.gradient)
            .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .scaleEffect(x: 1, y: isClosed ? 0.08 : 1)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: size, height: size)
            .shadow(color: Theme.indigo.opacity(0.35), radius: size * 0.14, y: size * 0.06)
            .task {
                guard blinks, !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.8))
                    withAnimation(.easeIn(duration: 0.07)) { isClosed = true }
                    try? await Task.sleep(for: .milliseconds(110))
                    withAnimation(.easeOut(duration: 0.14)) { isClosed = false }
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Status card

/// Large live status readout used at the top of Settings.
struct StatusCard: View {
    let controller: AttentionController

    var body: some View {
        let mood = controller.menuMood

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                shape
                    .fill(mood.accentGradient)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                    .overlay {
                        Image(systemName: mood.symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 48, height: 48)
                    .shadow(color: mood.badgeShadow.opacity(0.25), radius: 6, y: 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(mood.headline)
                            .font(.headline)
                        if let value = mood.badgeValue {
                            Text(value)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(mood.accentColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(mood.accentColor.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(mood.subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(controller.todaySummary)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }

            if let progress = mood.progress {
                MoodProgressBar(progress: progress, gradient: mood.accentGradient, height: 4)
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: controller.menuBarSymbol)
        .accessibilityElement(children: .combine)
    }
}

struct MoodProgressBar: View {
    let progress: Double
    let gradient: LinearGradient
    var height: CGFloat = 3.5

    var body: some View {
        let clamped = min(1, max(0, progress))
        Capsule()
            .fill(Color.primary.opacity(0.08))
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(gradient)
                        .frame(width: max(4, proxy.size.width * clamped))
                }
            }
            .clipShape(Capsule())
            .animation(.easeOut(duration: 0.25), value: clamped)
    }
}

// MARK: - Feature row

struct FeatureRow: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.gradient)
                .frame(width: 40, height: 40)
                .background(Theme.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Preset card

struct PresetCard: View {
    let preset: DetectionPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: preset.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isSelected ? Theme.teal : Color.secondary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.teal)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(preset.title)
                    .font(.headline)
                Text(preset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(timings)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(shape.fill(isSelected ? Theme.teal.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(shape.strokeBorder(isSelected ? Theme.teal : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var timings: String {
        let values = preset.values
        return "Idle \(Int(values.idle))s · Check \(Int(values.poll))s · Grace \(Int(values.grace))s"
    }
}

// MARK: - Labeled slider

struct SecondsSlider: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: step)
                    .frame(width: 170)
                Text("\(Int(value)) s")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

// MARK: - Mode & Target cards

struct ModeCard: View {
    let mode: DetectionMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: mode.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isSelected ? Theme.teal : Color.secondary)
                    Spacer()
                    if let badge = mode.badge {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.teal.opacity(0.18), in: Capsule())
                            .foregroundStyle(Theme.teal)
                    }
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.teal)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(mode.title)
                    .font(.headline)
                Text(mode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(shape.fill(isSelected ? Theme.teal.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(shape.strokeBorder(isSelected ? Theme.teal : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct TargetCard: View {
    let target: DetectionTarget
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: target.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isSelected ? Theme.teal : Color.secondary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.teal)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(target.title)
                    .font(.headline)
                Text(target.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 102, alignment: .topLeading)
            .background(shape.fill(isSelected ? Theme.teal.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(shape.strokeBorder(isSelected ? Theme.teal : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Camera picker

/// Chooses which camera Blink uses: Automatic (whatever macOS prefers, which
/// follows a closed lid or a nearby iPhone), the built-in camera, an external
/// webcam, or Continuity Camera.
struct CameraPicker: View {
    @Bindable var controller: AttentionController

    var body: some View {
        let catalog = controller.cameraCatalog
        Picker(selection: $controller.selectedCameraID) {
            Label(automaticTitle, systemImage: "sparkles")
                .tag(AttentionController.automaticCamera)
            ForEach(catalog.options) { option in
                Label(option.name, systemImage: option.symbol)
                    .tag(option.id)
            }
            if controller.selectedCameraID != AttentionController.automaticCamera,
               catalog.option(withID: controller.selectedCameraID) == nil {
                Text("Disconnected camera")
                    .tag(controller.selectedCameraID)
            }
        } label: {
            Label("Camera", systemImage: "camera")
        }
    }

    private var automaticTitle: String {
        if let name = controller.cameraCatalog.preferredName {
            return "Automatic (\(name))"
        }
        return "Automatic"
    }
}
