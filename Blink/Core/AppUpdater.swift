//
//  AppUpdater.swift
//  Blink
//
//  Checks GitHub Releases for new versions, verifies SHA-256 checksums,
//  stages the updated app bundle, swaps it in place, and relaunches Blink.
//

import AppKit
import CryptoKit
import Foundation
import Observation

// MARK: - Models

struct AppRelease: Identifiable, Equatable, Sendable {
    let tagName: String
    let version: String
    let title: String
    let notes: String
    let htmlURL: URL
    let publishedAt: Date?
    let assetName: String?
    let assetSize: Int64
    let downloadURL: URL?
    let sha256Digest: String?

    var id: String { tagName }
}

enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(Date)
    case available(AppRelease)
    case downloading(AppRelease, progress: Double)
    case verifying(AppRelease)
    case installing(AppRelease)
    case error(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        case .idle, .upToDate, .available, .error:
            return false
        }
    }
}

// MARK: - Updater

@MainActor
@Observable
final class AppUpdater {
    static let repoSlug = "balshaansingh29/Blink"
    static let releasesPageURL = URL(string: "https://github.com/\(repoSlug)/releases")!
    private static let checkInterval: TimeInterval = 12 * 3600

    private enum Keys {
        static let autoCheckEnabled = "updater.autoCheckEnabled"
        static let lastCheckedAt = "updater.lastCheckedAt"
        static let skippedVersion = "updater.skippedVersion"
    }

    var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: Keys.autoCheckEnabled)
            if autoCheckEnabled {
                schedulePeriodicChecks()
            } else {
                backgroundTask?.cancel()
                backgroundTask = nil
            }
        }
    }

    private(set) var state: UpdateState = .idle
    private(set) var availableRelease: AppRelease?
    private(set) var lastCheckedAt: Date?
    private(set) var skippedVersion: String?

    let currentVersion: String
    let currentBuild: String

    /// Called when an automatic background check discovers an unskipped newer release.
    @ObservationIgnored var onAutomaticUpdateFound: ((AppRelease) -> Void)?

    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?
    @ObservationIgnored private var shouldRunAutoChecks: () -> Bool = { true }

    init() {
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0"
        self.currentBuild = (info?["CFBundleVersion"] as? String) ?? "1"

        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.autoCheckEnabled: true,
        ])
        self.autoCheckEnabled = defaults.bool(forKey: Keys.autoCheckEnabled)
        self.lastCheckedAt = defaults.object(forKey: Keys.lastCheckedAt) as? Date
        self.skippedVersion = defaults.string(forKey: Keys.skippedVersion)
    }

    // MARK: - Public actions

    /// Starts periodic background checks (on launch if due, and every 12 hours while running).
    func startAutomaticChecks(when ready: @escaping () -> Bool) {
        shouldRunAutoChecks = ready
        schedulePeriodicChecks()
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !state.isBusy else { return }

        if userInitiated {
            state = .checking
        }

        do {
            let release = try await fetchLatestRelease()
            let now = Date()
            lastCheckedAt = now
            UserDefaults.standard.set(now, forKey: Keys.lastCheckedAt)

            if let release, Self.isVersion(release.version, newerThan: currentVersion) {
                availableRelease = release
                state = .available(release)
                if !userInitiated && skippedVersion != release.version {
                    onAutomaticUpdateFound?(release)
                }
            } else {
                availableRelease = nil
                state = .upToDate(now)
            }
        } catch {
            if userInitiated {
                state = .error(error.localizedDescription)
            }
        }
    }

    func install(_ release: AppRelease) async {
        guard activeTask == nil else { return }
        guard let downloadURL = release.downloadURL, let assetName = release.assetName else {
            state = .error("This release does not include a downloadable macOS app package.")
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.activeTask = nil }

            do {
                self.state = .downloading(release, progress: 0)
                let workDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("BlinkUpdate-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

                let archiveURL = workDir.appendingPathComponent(assetName)
                try await UpdateDownloader.download(from: downloadURL, to: archiveURL) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case .downloading = self.state {
                            self.state = .downloading(release, progress: progress)
                        }
                    }
                }

                try Task.checkCancellation()
                self.state = .verifying(release)
                try await Task.detached(priority: .userInitiated) {
                    try Self.verifyArchive(at: archiveURL, expectedDigest: release.sha256Digest)
                }.value

                try Task.checkCancellation()
                self.state = .installing(release)
                let stagedApp = try await Task.detached(priority: .userInitiated) {
                    try Self.extractApp(from: archiveURL, in: workDir)
                }.value

                let targetApp = Self.targetApplicationURL()
                try Self.launchSwapAndRelaunch(
                    stagedApp: stagedApp,
                    targetApp: targetApp,
                    workDir: workDir
                )

                NSApplication.shared.terminate(nil)
            } catch is CancellationError {
                if let available = self.availableRelease {
                    self.state = .available(available)
                } else {
                    self.state = .idle
                }
            } catch {
                self.state = .error(error.localizedDescription)
            }
        }

        activeTask = task
        await task.value
    }

    func cancelDownload() {
        activeTask?.cancel()
        activeTask = nil
        if let release = availableRelease {
            state = .available(release)
        } else {
            state = .idle
        }
    }

    func skip(_ release: AppRelease) {
        skippedVersion = release.version
        UserDefaults.standard.set(release.version, forKey: Keys.skippedVersion)
    }

    func openReleasesPage() {
        let url = availableRelease?.htmlURL ?? Self.releasesPageURL
        NSWorkspace.shared.open(url)
    }

    // MARK: - Background scheduling

    private func schedulePeriodicChecks() {
        backgroundTask?.cancel()
        guard autoCheckEnabled else { return }

        backgroundTask = Task { [weak self] in
            // Short delay so app launch stays snappy.
            try? await Task.sleep(for: .seconds(4))
            while !Task.isCancelled {
                guard let self else { return }
                if self.autoCheckEnabled && self.shouldRunAutoChecks() {
                    let due: Bool
                    if let last = self.lastCheckedAt {
                        due = Date().timeIntervalSince(last) >= Self.checkInterval
                    } else {
                        due = true
                    }
                    if due {
                        await self.checkForUpdates(userInitiated: false)
                    }
                }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    // MARK: - GitHub Releases API

    private func fetchLatestRelease() async throws -> AppRelease? {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(Self.repoSlug)/releases/latest") else {
            throw UpdateError.invalidURL
        }

        var request = URLRequest(url: apiURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Blink/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.badResponse
        }
        if http.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdateError.httpStatus(http.statusCode)
        }

        let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        guard !payload.draft, !payload.prerelease else { return nil }
        return Self.parseRelease(payload)
    }

    nonisolated private static func parseRelease(_ payload: GitHubReleasePayload) -> AppRelease? {
        guard let htmlURL = URL(string: payload.htmlUrl) else { return nil }
        let version = normalizedVersion(payload.tagName)
        guard !version.isEmpty else { return nil }

        // Prefer .zip for fast native extraction without mounting disk images; fall back to .dmg.
        let zipAsset = payload.assets.first { $0.name.lowercased().hasSuffix(".zip") }
        let dmgAsset = payload.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
        let chosenAsset = zipAsset ?? dmgAsset

        let downloadURL = chosenAsset.flatMap { URL(string: $0.browserDownloadUrl) }
        let digest = chosenAsset?.digest.flatMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("sha256:") {
                return String(trimmed.dropFirst(7)).lowercased()
            }
            return trimmed.isEmpty ? nil : trimmed.lowercased()
        }

        let formatter = ISO8601DateFormatter()
        let publishedAt = payload.publishedAt.flatMap { formatter.date(from: $0) }
        let rawTitle = (payload.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? "Blink \(version)" : rawTitle

        return AppRelease(
            tagName: payload.tagName,
            version: version,
            title: title,
            notes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            htmlURL: htmlURL,
            publishedAt: publishedAt,
            assetName: chosenAsset?.name,
            assetSize: chosenAsset?.size ?? 0,
            downloadURL: downloadURL,
            sha256Digest: digest
        )
    }

    // MARK: - Version Comparison

    nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = versionComponents(candidate)
        let rhs = versionComponents(current)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    nonisolated static func normalizedVersion(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("v") {
            cleaned.removeFirst()
        }
        if let dash = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dash])
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func versionComponents(_ raw: String) -> [Int] {
        normalizedVersion(raw)
            .split(separator: ".")
            .map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    // MARK: - Verification & Extraction

    nonisolated private static func verifyArchive(at fileURL: URL, expectedDigest: String?) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            throw UpdateError.emptyDownload
        }

        guard let expectedDigest, !expectedDigest.isEmpty else { return }

        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == expectedDigest.lowercased() else {
            throw UpdateError.checksumMismatch
        }
    }

    nonisolated private static func extractApp(from archiveURL: URL, in workDir: URL) throws -> URL {
        let stagedDir = workDir.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.createDirectory(at: stagedDir, withIntermediateDirectories: true)

        let ext = archiveURL.pathExtension.lowercased()
        if ext == "zip" {
            let unpackDir = workDir.appendingPathComponent("unpack", isDirectory: true)
            try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)
            try runTool("/usr/bin/ditto", args: ["-xk", archiveURL.path, unpackDir.path])
            let sourceApp = try findAppBundle(in: unpackDir)
            let destApp = stagedDir.appendingPathComponent("Blink.app")
            try runTool("/usr/bin/ditto", args: [sourceApp.path, destApp.path])
            _ = try? runTool("/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", destApp.path])
            return destApp
        } else if ext == "dmg" {
            let mountPoint = workDir.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
            try runTool("/usr/bin/hdiutil", args: [
                "attach", archiveURL.path,
                "-nobrowse", "-readonly", "-noverify",
                "-mountpoint", mountPoint.path,
            ])
            defer {
                _ = try? runTool("/usr/bin/hdiutil", args: ["detach", mountPoint.path, "-quiet", "-force"])
            }
            let sourceApp = try findAppBundle(in: mountPoint)
            let destApp = stagedDir.appendingPathComponent("Blink.app")
            try runTool("/usr/bin/ditto", args: [sourceApp.path, destApp.path])
            _ = try? runTool("/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", destApp.path])
            return destApp
        } else {
            throw UpdateError.unsupportedArchive
        }
    }

    nonisolated private static func findAppBundle(in directory: URL) throws -> URL {
        let items = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        if let exact = items.first(where: { $0.lastPathComponent == "Blink.app" }) {
            return exact
        }
        if let anyApp = items.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return anyApp
        }
        throw UpdateError.missingAppBundle
    }

    // MARK: - Bundle Target & Swap

    private static func targetApplicationURL() -> URL {
        let current = Bundle.main.bundleURL
        guard current.pathExtension.lowercased() == "app" else {
            return preferredApplicationsTarget()
        }
        if isEphemeralLocation(current) {
            return preferredApplicationsTarget()
        }
        let parentPath = current.deletingLastPathComponent().standardizedFileURL.path
        let userAppsPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .standardizedFileURL.path
        if parentPath != "/Applications" && parentPath != userAppsPath {
            // Preserve local dev/custom install path if it's a real non-ephemeral folder,
            // otherwise default to /Applications.
            return current
        }
        let systemApps = URL(fileURLWithPath: "/Applications/Blink.app")
        if current.standardizedFileURL.path != systemApps.path,
           FileManager.default.fileExists(atPath: systemApps.path) {
            return systemApps
        }
        return current
    }

    private static func preferredApplicationsTarget() -> URL {
        let fm = FileManager.default
        let systemApps = URL(fileURLWithPath: "/Applications/Blink.app")
        if fm.fileExists(atPath: systemApps.path) || fm.isWritableFile(atPath: "/Applications") {
            return systemApps
        }
        let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        try? fm.createDirectory(at: userApps, withIntermediateDirectories: true)
        return userApps.appendingPathComponent("Blink.app")
    }

    private static func isEphemeralLocation(_ bundleURL: URL) -> Bool {
        let path = bundleURL.standardizedFileURL.path
        if path.hasPrefix("/Volumes/")
            || path.contains("/AppTranslocation/")
            || path.hasPrefix("/private/var/folders/")
            || path.hasPrefix("/tmp/") {
            return true
        }
        let tempPath = FileManager.default.temporaryDirectory.standardizedFileURL.path
        if path.hasPrefix(tempPath) { return true }
        if let values = try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]),
           values.volumeIsReadOnly == true {
            return true
        }
        return false
    }

    private static func isWritableWithoutElevation(_ targetURL: URL) -> Bool {
        let fm = FileManager.default
        let parent = targetURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else { return false }
        guard fm.fileExists(atPath: targetURL.path) else { return true }
        guard fm.isDeletableFile(atPath: targetURL.path) else { return false }

        let probes = [
            targetURL.path,
            targetURL.appendingPathComponent("Contents").path,
            targetURL.appendingPathComponent("Contents/MacOS").path,
            targetURL.appendingPathComponent("Contents/MacOS/Blink").path,
            targetURL.appendingPathComponent("Contents/Info.plist").path,
        ]
        return probes.allSatisfy { !fm.fileExists(atPath: $0) || fm.isWritableFile(atPath: $0) }
    }

    private static func launchSwapAndRelaunch(stagedApp: URL, targetApp: URL, workDir: URL) throws {
        let needsElevation = !isWritableWithoutElevation(targetApp)
        let pid = ProcessInfo.processInfo.processIdentifier
        let uid = getuid()
        let jobLabel = "app.blink.Blink.updater.\(UUID().uuidString.prefix(8))"
        let scriptURL = workDir.appendingPathComponent("install_update.sh")

        let script = """
        #!/bin/sh
        set -u
        PID="$1"
        STAGED="$2"
        DST="$3"
        WORK="$4"
        TARGET_UID="$5"
        JOB_LABEL="$6"
        BACKUP="${DST}.backup-$$"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 120 ]; do
            sleep 0.25
            i=$((i + 1))
        done
        sleep 0.4

        mkdir -p "$(dirname "$DST")"

        if [ -e "$DST" ]; then
            /bin/mv -f "$DST" "$BACKUP" || {
                /bin/rm -rf "$WORK"
                [ -n "$JOB_LABEL" ] && [ -n "$TARGET_UID" ] && /bin/launchctl bootout "gui/$TARGET_UID/$JOB_LABEL" >/dev/null 2>&1 || true
                exit 1
            }
        fi

        if /bin/mv -f "$STAGED" "$DST"; then
            /bin/rm -rf "$BACKUP"
            /usr/bin/xattr -dr com.apple.quarantine "$DST" 2>/dev/null || true
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DST" >/dev/null 2>&1 || true
            if [ "$(id -u)" -eq 0 ] && [ -n "$TARGET_UID" ]; then
                TARGET_USER="$(id -un "$TARGET_UID" 2>/dev/null || true)"
                if [ -n "$TARGET_USER" ]; then
                    /usr/sbin/chown -R "$TARGET_USER":staff "$DST" 2>/dev/null || true
                    /bin/launchctl asuser "$TARGET_UID" /usr/bin/open -n "$DST" >/dev/null 2>&1 \
                        || /usr/bin/su -l "$TARGET_USER" -c "/usr/bin/open -n '$DST'" >/dev/null 2>&1 \
                        || /usr/bin/open -n "$DST"
                else
                    /usr/bin/open -n "$DST" || /usr/bin/open "$DST"
                fi
            else
                /usr/bin/open -n "$DST" || /usr/bin/open "$DST"
            fi
        else
            [ -e "$BACKUP" ] && [ ! -e "$DST" ] && /bin/mv -f "$BACKUP" "$DST"
            /bin/rm -rf "$WORK"
            [ -n "$JOB_LABEL" ] && [ -n "$TARGET_UID" ] && /bin/launchctl bootout "gui/$TARGET_UID/$JOB_LABEL" >/dev/null 2>&1 || true
            exit 1
        fi

        /bin/rm -rf "$WORK"
        [ -n "$JOB_LABEL" ] && [ -n "$TARGET_UID" ] && /bin/launchctl bootout "gui/$TARGET_UID/$JOB_LABEL" >/dev/null 2>&1 || true
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        if needsElevation {
            let escaped = [scriptURL.path, "\(pid)", stagedApp.path, targetApp.path, workDir.path, "\(uid)", ""]
                .map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                .joined(separator: " ")
            let appleScriptSource = "do shell script \"nohup /bin/sh \(escaped) </dev/null >/dev/null 2>&1 &\" with administrator privileges"
            var errorInfo: NSDictionary?
            guard let appleScript = NSAppleScript(source: appleScriptSource) else {
                throw UpdateError.installFailed("Unable to prepare administrator installer.")
            }
            appleScript.executeAndReturnError(&errorInfo)
            if let errorInfo {
                let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "Administrator permission was denied."
                throw UpdateError.installFailed(message)
            }
        } else {
            // Run as an independent launchd job in the user's GUI domain so launchd does not
            // reap the updater script when Blink terminates and its app service exits.
            let plistURL = workDir.appendingPathComponent("relaunch.plist")
            let logURL = workDir.appendingPathComponent("updater.log")
            let plist: [String: Any] = [
                "Label": jobLabel,
                "LimitLoadToSessionType": "Aqua",
                "RunAtLoad": true,
                "ProgramArguments": [
                    "/bin/sh",
                    scriptURL.path,
                    "\(pid)",
                    stagedApp.path,
                    targetApp.path,
                    workDir.path,
                    "\(uid)",
                    jobLabel,
                ],
                "StandardOutPath": logURL.path,
                "StandardErrorPath": logURL.path,
            ]
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: plistURL, options: .atomic)

            let bootstrap = Process()
            bootstrap.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            bootstrap.arguments = ["bootstrap", "gui/\(uid)", plistURL.path]
            bootstrap.standardInput = FileHandle.nullDevice
            bootstrap.standardOutput = FileHandle.nullDevice
            bootstrap.standardError = FileHandle.nullDevice
            try bootstrap.run()
            bootstrap.waitUntilExit()

            if bootstrap.terminationStatus != 0 {
                // Fallback: detach into a new POSIX session so parent exit doesn't signal the child.
                let fallback = Process()
                fallback.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                fallback.arguments = [
                    "-MPOSIX=setsid",
                    "-e",
                    "my $pid = fork(); exit 0 if $pid; setsid(); exec @ARGV;",
                    "/bin/sh",
                    scriptURL.path,
                    "\(pid)",
                    stagedApp.path,
                    targetApp.path,
                    workDir.path,
                    "\(uid)",
                    "",
                ]
                fallback.standardInput = FileHandle.nullDevice
                fallback.standardOutput = FileHandle.nullDevice
                fallback.standardError = FileHandle.nullDevice
                try fallback.run()
                fallback.waitUntilExit()
            }
        }
    }

    @discardableResult
    nonisolated private static func runTool(_ path: String, args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw UpdateError.installFailed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }
}

// MARK: - Download Helper

private final class UpdateDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?

    private init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    static func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let helper = UpdateDownloader(destination: destination, onProgress: onProgress)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                helper.setContinuation(cont)
                let config = URLSessionConfiguration.ephemeral
                config.requestCachePolicy = .reloadIgnoringLocalCacheData
                let session = URLSession(configuration: config, delegate: helper, delegateQueue: nil)
                helper.setSession(session)
                session.downloadTask(with: url).resume()
            }
        } onCancel: {
            helper.cancel()
        }
    }

    private func setContinuation(_ cont: CheckedContinuation<Void, Error>) {
        lock.withLock { continuation = cont }
    }

    private func setSession(_ urlSession: URLSession) {
        lock.withLock { session = urlSession }
    }

    private func takeContinuation() -> (CheckedContinuation<Void, Error>?, URLSession?) {
        lock.withLock {
            let cont = continuation
            continuation = nil
            return (cont, session)
        }
    }

    private func cancel() {
        let (cont, urlSession) = takeContinuation()
        urlSession?.invalidateAndCancel()
        cont?.resume(throwing: CancellationError())
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(fraction)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let (cont, _) = takeContinuation()
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw UpdateError.httpStatus(http.statusCode)
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            onProgress(1.0)
            cont?.resume()
        } catch {
            cont?.resume(throwing: error)
        }
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let (cont, _) = takeContinuation()
            cont?.resume(throwing: error)
            session.finishTasksAndInvalidate()
        }
    }
}

// MARK: - GitHub API & Errors

private struct GitHubReleasePayload: Decodable, Sendable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlUrl: String
    let publishedAt: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    struct Asset: Decodable, Sendable {
        let name: String
        let size: Int64
        let browserDownloadUrl: String
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case size
            case browserDownloadUrl = "browser_download_url"
            case digest
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
        case draft
        case prerelease
        case assets
    }
}

private enum UpdateError: LocalizedError, Sendable {
    case invalidURL
    case badResponse
    case httpStatus(Int)
    case emptyDownload
    case checksumMismatch
    case unsupportedArchive
    case missingAppBundle
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid update URL."
        case .badResponse:
            return "Unexpected response from GitHub."
        case .httpStatus(let code):
            return "GitHub returned HTTP \(code)."
        case .emptyDownload:
            return "Downloaded update file was empty."
        case .checksumMismatch:
            return "Update verification failed (SHA-256 mismatch)."
        case .unsupportedArchive:
            return "Unsupported update package format."
        case .missingAppBundle:
            return "Could not find Blink.app inside the downloaded update."
        case .installFailed(let message):
            return message.isEmpty ? "Could not install the update." : message
        }
    }
}
