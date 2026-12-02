//
//  UpdateView.swift
//  Blink
//
//  Software update window for checking, reviewing release notes, downloading,
//  verifying, and installing updates from GitHub Releases.
//

import SwiftUI

struct UpdateView: View {
    @Bindable var updater: AppUpdater
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(20)
            Divider()
            footer
        }
        .frame(width: 460, height: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            BlinkEyeMark(size: 52, blinks: false)
            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            Theme.gradient
                .opacity(0.08)
        )
    }

    private var headerTitle: String {
        switch updater.state {
        case .checking:
            return "Checking for Updates…"
        case .available(let release):
            return "Blink \(release.version) Is Available"
        case .downloading(let release, _):
            return "Downloading Blink \(release.version)"
        case .verifying(let release):
            return "Verifying Blink \(release.version)…"
        case .installing(let release):
            return "Installing Blink \(release.version)…"
        case .upToDate:
            return "You're Up to Date"
        case .error:
            return "Update Check Failed"
        case .idle:
            return "Software Update"
        }
    }

    private var headerSubtitle: String {
        switch updater.state {
        case .available(let release):
            let sizeText = release.assetSize > 0
                ? " · \(ByteCountFormatter.string(fromByteCount: release.assetSize, countStyle: .file))"
                : ""
            return "Current version: \(updater.currentVersion) → New: \(release.version)\(sizeText)"
        case .upToDate(let checkedAt):
            return "Blink \(updater.currentVersion) (\(updater.currentBuild)) · Checked \(checkedAt.formatted(date: .omitted, time: .shortened))"
        default:
            return "Installed version: \(updater.currentVersion) (\(updater.currentBuild))"
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch updater.state {
        case .idle, .checking:
            statusCard(
                symbol: nil,
                tint: Theme.teal,
                title: "Contacting GitHub Releases…",
                subtitle: "Checking for the latest version of Blink."
            )

        case .upToDate(let checkedAt):
            VStack(alignment: .leading, spacing: 14) {
                statusCard(
                    symbol: "checkmark.circle.fill",
                    tint: .green,
                    title: "Blink \(updater.currentVersion) is the latest version.",
                    subtitle: "Last checked \(checkedAt.formatted(date: .abbreviated, time: .shortened))."
                )
                Toggle("Check for updates automatically", isOn: $updater.autoCheckEnabled)
                    .toggleStyle(.switch)
            }

        case .available(let release):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Release Notes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let date = release.publishedAt {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                ScrollView {
                    ReleaseNotesView(markdown: release.notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08))
                )
            }

        case .downloading(_, let progress):
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: progress)
                        .tint(Theme.teal)
                    HStack {
                        Text("Downloading update package…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer()
            }

        case .verifying:
            statusCard(
                symbol: nil,
                tint: Theme.teal,
                title: "Verifying package integrity…",
                subtitle: "Checking SHA-256 checksum before installing."
            )

        case .installing:
            statusCard(
                symbol: nil,
                tint: Theme.teal,
                title: "Installing update…",
                subtitle: "Replacing Blink and relaunching automatically."
            )

        case .error(let message):
            VStack(alignment: .leading, spacing: 14) {
                statusCard(
                    symbol: "exclamationmark.triangle.fill",
                    tint: .orange,
                    title: "Could not complete the update",
                    subtitle: message
                )
                Spacer()
            }
        }
    }

    private func statusCard(symbol: String?, tint: Color, title: String, subtitle: String) -> some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 34))
                    .foregroundStyle(tint)
            } else {
                ProgressView()
                    .controlSize(.large)
            }
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        HStack {
            switch updater.state {
            case .available(let release):
                Button("Skip This Version") {
                    updater.skip(release)
                    onClose()
                }
                Spacer()
                Button("Later") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)

                if release.downloadURL != nil {
                    Button("Install & Relaunch") {
                        Task { await updater.install(release) }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Download on GitHub…") {
                        updater.openReleasesPage()
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }

            case .downloading:
                Spacer()
                Button("Cancel") {
                    updater.cancelDownload()
                }
                .keyboardShortcut(.cancelAction)

            case .checking, .verifying, .installing, .idle:
                Spacer()
                Button("Close") {
                    onClose()
                }
                .disabled(updater.state.isBusy)

            case .upToDate:
                Button("View Releases…") {
                    updater.openReleasesPage()
                }
                Spacer()
                Button("Check Again") {
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
                Button("OK") {
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .error:
                Button("Open Releases Page…") {
                    updater.openReleasesPage()
                }
                Spacer()
                Button("Close") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                Button("Try Again") {
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.bar)
    }
}

// MARK: - Release Notes Renderer

private struct ReleaseNotesView: View {
    let markdown: String

    private enum Block: Identifiable {
        case heading(Int, String)
        case bullet(Int, String)
        case paragraph(Int, String)

        var id: Int {
            switch self {
            case .heading(let idx, _), .bullet(let idx, _), .paragraph(let idx, _):
                return idx
            }
        }
    }

    private var blocks: [Block] {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return [.paragraph(0, "Bug fixes and improvements.")]
        }

        var result: [Block] = []
        for (idx, rawLine) in trimmed.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                let heading = line.drop { $0 == "#" || $0 == " " }
                if !heading.isEmpty {
                    result.append(.heading(idx, String(heading)))
                }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                let item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !item.isEmpty {
                    result.append(.bullet(idx, item))
                }
            } else {
                result.append(.paragraph(idx, line))
            }
        }
        return result.isEmpty ? [.paragraph(0, "Bug fixes and improvements.")] : result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let text):
                    Text(inlineMarkdown(text))
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 2)
                case .bullet(_, let text):
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(inlineMarkdown(text))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .paragraph(_, let text):
                    Text(inlineMarkdown(text))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func inlineMarkdown(_ raw: String) -> AttributedString {
        (try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        )) ?? AttributedString(raw)
    }
}
