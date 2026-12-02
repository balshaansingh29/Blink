//
//  CameraSampler.swift
//  Blink
//
//  Steps B and C: a duty-cycled, short burst camera check followed by on-device
//  Vision face, head-pose, and person-presence analysis.
//
//  Each check builds a fresh AVCaptureSession, lets auto-exposure settle
//  (~350 ms), evaluates up to 3 frames (stopping on the very first frame that
//  confirms attention/presence so a normal glance takes no extra time while
//  surviving blinks and slight motion), then stops the session immediately so
//  the camera hardware (and its green LED) stays completely off between checks.
//
//  Threading: everything AVFoundation and Vision related runs on one dedicated
//  serial utility queue (`workQueue`). Sample buffers come in on a separate
//  serial queue (`frameQueue`) so `workQueue` can block waiting for a frame
//  without deadlocking. The main actor only ever awaits a `Sendable` result.
//

import AVFoundation
import CoreMedia
import Foundation
import Vision

/// What Blink checks for during a camera sample.
enum DetectionTarget: String, CaseIterable, Identifiable, Sendable {
    /// Require a face turned toward the screen within the configured head-angle tolerance.
    case attention
    /// Require any person (face at any angle or upper body) visible to the camera.
    case person

    var id: String { rawValue }

    var title: String {
        switch self {
        case .attention: return "Looking at Screen"
        case .person: return "Person Present"
        }
    }

    var shortTitle: String {
        switch self {
        case .attention: return "Looking"
        case .person: return "Person"
        }
    }

    var subtitle: String {
        switch self {
        case .attention:
            return "Keeps the screen awake while your face is turned toward the display."
        case .person:
            return "Keeps the screen awake whenever a person is visible \u{2014} no need to look at the screen."
        }
    }

    var symbol: String {
        switch self {
        case .attention: return "eye"
        case .person: return "person.fill"
        }
    }
}

enum AttentionCheckResult: Sendable, Equatable {
    /// A face is looking at the screen (yaw/pitch in radians).
    case attention(yaw: Double, pitch: Double?)
    /// A person is present in frame (any face or upper-body detection), used in `.person` mode.
    case personPresent(viaFace: Bool, yaw: Double?, pitch: Double?)
    /// One or more faces found, but none facing the screen.
    case lookingAway(yaw: Double?, pitch: Double?)
    /// The frame had no face or person in it (and lighting looked sufficient).
    case noFace
    /// The frame had no detection and ambient luma was too dark to see clearly.
    case tooDark
    /// Another application is actively using the selected camera (e.g. a video call).
    case inUseByAnotherApp
    /// The check was cancelled (e.g. the app was paused mid-capture).
    case cancelled
    /// The app doesn't have camera permission.
    case notAuthorized
    /// No camera found, camera busy, no frame delivered, or Vision failed.
    case unavailable(String)
}

struct PoseTestReading: Sendable, Equatable {
    enum Outcome: Sendable, Equatable {
        case facingScreen
        case personPresent(viaFace: Bool)
        case lookingAway
        case noFace
        case tooDark
        case inUseByAnotherApp
        case notAuthorized
        case unavailable(String)
    }

    let outcome: Outcome
    let yawDegrees: Int?
    let pitchDegrees: Int?
}

final class CameraSampler: @unchecked Sendable {
    // MARK: Attention thresholds

    /// ±0.65 rad ≈ ±37°: head turned across wide or dual displays.
    static let maxYaw: Double = 0.65
    /// ±0.78 rad ≈ ±45°: generous tilt tolerance since webcams sit above the display
    /// and reading the lower half of the screen angles the head downward.
    static let maxPitch: Double = 0.78
    /// Minimum Vision confidence required for presence detections.
    static let minFaceConfidenceForPerson: VNConfidence = 0.35
    static let minHumanConfidenceForPerson: VNConfidence = 0.45
    /// Minimum average Y-plane luma (0...255) before reporting low light when nothing is found.
    static let minLumaThreshold: Double = 22
    /// How long to let auto-exposure and white balance settle after the session starts.
    static let exposureSettleDelay: TimeInterval = 0.35
    /// Give up on a frame after this long (on top of the settle delay).
    static let frameTimeout: TimeInterval = 2.0
    /// External webcams and iPhones (Continuity Camera) take longer to start
    /// streaming and to settle their exposure than the built-in camera.
    static let externalSettleDelay: TimeInterval = 0.8
    static let externalFrameTimeout: TimeInterval = 5.0
    /// Number of frames to inspect before concluding nobody is looking / present.
    static let maxBurstAttempts = 3
    /// Brief gap between burst frames when the first frame missed (e.g. mid-blink).
    static let burstRetryDelay: TimeInterval = 0.14

    // MARK: Queues & state

    private let workQueue = DispatchQueue(label: "app.blink.camera.work", qos: .utility)
    private let frameQueue = DispatchQueue(label: "app.blink.camera.frames", qos: .utility)

    /// Protects `activeCollector`. It is the only state shared across threads.
    private let lock = NSLock()
    private var activeCollector: FrameCollector?

    // MARK: Public API

    /// Captures up to `maxBurstAttempts` frames (stopping immediately on confirmation)
    /// and analyses them. Safe to call from any actor; the work happens on the
    /// private serial queue so calls never overlap.
    func check(
        cameraID: String? = nil,
        target: DetectionTarget = .attention,
        maxYaw: Double = CameraSampler.maxYaw,
        maxPitch: Double = CameraSampler.maxPitch
    ) async -> AttentionCheckResult {
        await withCheckedContinuation { (continuation: CheckedContinuation<AttentionCheckResult, Never>) in
            workQueue.async {
                continuation.resume(returning: self.performCheck(
                    cameraID: cameraID,
                    target: target,
                    maxYaw: maxYaw,
                    maxPitch: maxPitch
                ))
            }
        }
    }

    /// Runs a diagnostic check using the current camera, target, & angle tolerance.
    func testPose(
        cameraID: String? = nil,
        target: DetectionTarget = .attention,
        maxYaw: Double = CameraSampler.maxYaw,
        maxPitch: Double = CameraSampler.maxPitch
    ) async -> PoseTestReading {
        let result = await check(cameraID: cameraID, target: target, maxYaw: maxYaw, maxPitch: maxPitch)
        return Self.reading(from: result)
    }

    /// Stops a capture that is in progress right away (used when pausing for
    /// Low Power Mode or low battery). It doesn't wait for teardown to finish.
    func cancelInFlight() {
        lock.lock()
        let collector = activeCollector
        lock.unlock()
        collector?.cancel()
    }

    // MARK: Capture (runs on workQueue)

    private func performCheck(
        cameraID: String?,
        target: DetectionTarget,
        maxYaw: Double,
        maxPitch: Double
    ) -> AttentionCheckResult {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            return .notAuthorized
        }
        let device: AVCaptureDevice
        if let cameraID, let chosen = AVCaptureDevice(uniqueID: cameraID) {
            device = chosen
        } else if let preferred = AVCaptureDevice.systemPreferredCamera {
            device = preferred
        } else if let fallback = AVCaptureDevice.default(for: .video) {
            device = fallback
        } else {
            return .unavailable("No camera found")
        }

        // Avoid interrupting active calls or flashing the LED when another app owns the camera.
        if device.isInUseByAnotherApplication {
            return .inUseByAnotherApp
        }

        let isBuiltIn = device.deviceType == .builtInWideAngleCamera
        let settleDelay = isBuiltIn ? Self.exposureSettleDelay : Self.externalSettleDelay
        let frameTimeout = isBuiltIn ? Self.frameTimeout : Self.externalFrameTimeout

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            return .unavailable(error.localizedDescription)
        }

        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        let collector = FrameCollector()

        session.beginConfiguration()
        // 640x480 / medium gives Vision noticeably sharper facial pose accuracy than .low
        // while staying very fast and low-power.
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        } else if session.canSetSessionPreset(.low) {
            session.sessionPreset = .low
        }

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return .unavailable("Camera is busy")
        }
        session.addInput(input)

        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ]
        output.setSampleBufferDelegate(collector, queue: frameQueue)

        guard session.canAddOutput(output) else {
            output.setSampleBufferDelegate(nil, queue: nil)
            session.removeInput(input)
            session.commitConfiguration()
            return .unavailable("Could not configure video output")
        }
        session.addOutput(output)
        session.commitConfiguration()

        setActiveCollector(collector)

        // Power the camera on, let exposure settle, then check up to 3 frames (early-exit on positive hit).
        session.startRunning()
        var bestResult: AttentionCheckResult = .unavailable("No frame received from camera")

        for attempt in 0..<Self.maxBurstAttempts {
            let delay = attempt == 0 ? settleDelay : Self.burstRetryDelay
            let timeout = attempt == 0 ? (settleDelay + frameTimeout) : 0.65
            collector.arm(settleDelay: delay)
            guard let sampleBuffer = collector.waitForFrame(timeout: timeout) else {
                if collector.isCancelled {
                    bestResult = .cancelled
                }
                break
            }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }
            let result = analyze(pixelBuffer, target: target, maxYaw: maxYaw, maxPitch: maxPitch)
            bestResult = Self.preferResult(result, over: bestResult)

            if case .attention = result { break }
            if case .personPresent = result { break }
            if case .unavailable = result { break }
            if collector.isCancelled {
                bestResult = .cancelled
                break
            }
        }

        // Power the camera off and release everything right away.
        session.stopRunning()
        output.setSampleBufferDelegate(nil, queue: nil)
        session.beginConfiguration()
        session.removeOutput(output)
        session.removeInput(input)
        session.commitConfiguration()
        setActiveCollector(nil)

        return collector.isCancelled ? .cancelled : bestResult
    }

    private func setActiveCollector(_ collector: FrameCollector?) {
        lock.lock()
        activeCollector = collector
        lock.unlock()
    }

    private static func preferResult(
        _ candidate: AttentionCheckResult,
        over current: AttentionCheckResult
    ) -> AttentionCheckResult {
        switch (candidate, current) {
        case (.attention, _), (.personPresent, _): return candidate
        case (_, .attention), (_, .personPresent): return current
        case (.lookingAway, .noFace), (.lookingAway, .tooDark), (.lookingAway, .unavailable): return candidate
        case (.noFace, .tooDark), (.noFace, .unavailable): return candidate
        case (.tooDark, .unavailable): return candidate
        default: return candidate
        }
    }

    // MARK: Vision (runs on workQueue)

    private func analyze(
        _ pixelBuffer: CVPixelBuffer,
        target: DetectionTarget,
        maxYaw: Double,
        maxPitch: Double
    ) -> AttentionCheckResult {
        let faceRequest = VNDetectFaceRectanglesRequest()
        // Revision 3 reports yaw, pitch and roll (macOS 12+).
        faceRequest.revision = VNDetectFaceRectanglesRequestRevision3

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])

        switch target {
        case .attention:
            do {
                try handler.perform([faceRequest])
            } catch {
                return .unavailable("Vision error: \(error.localizedDescription)")
            }

            let faces = faceRequest.results ?? []
            guard !faces.isEmpty else {
                return Self.isLowLight(pixelBuffer) ? .tooDark : .noFace
            }

            var closest: (yaw: Double?, pitch: Double?)?
            for face in faces {
                let yaw = face.yaw?.doubleValue
                let pitch = face.pitch?.doubleValue
                if Self.isFacingScreen(face: face, yaw: yaw, pitch: pitch, maxYaw: maxYaw, maxPitch: maxPitch) {
                    return .attention(yaw: yaw ?? 0, pitch: pitch)
                }
                // Remember the face closest to facing the screen, to show in the UI.
                if closest == nil || abs(yaw ?? .infinity) < abs(closest?.yaw ?? .infinity) {
                    closest = (yaw, pitch)
                }
            }
            return .lookingAway(yaw: closest?.yaw, pitch: closest?.pitch)

        case .person:
            let humanRequest = VNDetectHumanRectanglesRequest()
            humanRequest.revision = VNDetectHumanRectanglesRequestRevision2
            humanRequest.upperBodyOnly = true

            do {
                try handler.perform([faceRequest, humanRequest])
            } catch {
                return .unavailable("Vision error: \(error.localizedDescription)")
            }

            // 1. Any face at any angle counts as a person present.
            let faces = (faceRequest.results ?? []).filter { $0.confidence >= Self.minFaceConfidenceForPerson }
            if let bestFace = faces.max(by: { $0.confidence < $1.confidence }) {
                return .personPresent(
                    viaFace: true,
                    yaw: bestFace.yaw?.doubleValue,
                    pitch: bestFace.pitch?.doubleValue
                )
            }

            // 2. Otherwise accept an upper-body human detection (sideways, looking down, turned away).
            let humans = (humanRequest.results ?? []).filter { $0.confidence >= Self.minHumanConfidenceForPerson }
            if !humans.isEmpty {
                return .personPresent(viaFace: false, yaw: nil, pitch: nil)
            }

            return Self.isLowLight(pixelBuffer) ? .tooDark : .noFace
        }
    }

    static func isFacingScreen(
        face: VNFaceObservation? = nil,
        yaw: Double?,
        pitch: Double?,
        maxYaw: Double = CameraSampler.maxYaw,
        maxPitch: Double = CameraSampler.maxPitch
    ) -> Bool {
        if let yaw {
            guard abs(yaw) <= maxYaw else { return false }
            if let pitch, abs(pitch) > maxPitch { return false }
            return true
        }

        // Rarely, Vision omits `yaw` on a high-confidence, roughly centered face.
        // Accept that as facing screen when confidence is strong rather than dropping the check.
        if let face, face.confidence >= 0.85 {
            let box = face.boundingBox
            let isCentered = (0.18...0.82).contains(box.midX) && box.width >= 0.10
            if isCentered, (pitch.map { abs($0) <= maxPitch } ?? true) {
                return true
            }
        }
        return false
    }

    private static func isLowLight(_ pixelBuffer: CVPixelBuffer) -> Bool {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 0 else { return false }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return false }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        guard width > 0, height > 0, bytesPerRow >= width else { return false }

        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        let stepX = max(1, width / 24)
        let stepY = max(1, height / 24)
        var total = 0
        var count = 0

        for y in stride(from: 0, to: height, by: stepY) {
            let rowOffset = y * bytesPerRow
            for x in stride(from: 0, to: width, by: stepX) {
                total += Int(bytes[rowOffset + x])
                count += 1
            }
        }
        guard count > 0 else { return false }
        return Double(total) / Double(count) < minLumaThreshold
    }

    private static func reading(from result: AttentionCheckResult) -> PoseTestReading {
        func degrees(_ radians: Double?) -> Int? {
            radians.map { Int(($0 * 180 / .pi).rounded()) }
        }
        switch result {
        case .attention(let yaw, let pitch):
            return PoseTestReading(
                outcome: .facingScreen,
                yawDegrees: degrees(yaw),
                pitchDegrees: degrees(pitch)
            )
        case .personPresent(let viaFace, let yaw, let pitch):
            return PoseTestReading(
                outcome: .personPresent(viaFace: viaFace),
                yawDegrees: degrees(yaw),
                pitchDegrees: degrees(pitch)
            )
        case .lookingAway(let yaw, let pitch):
            return PoseTestReading(
                outcome: .lookingAway,
                yawDegrees: degrees(yaw),
                pitchDegrees: degrees(pitch)
            )
        case .noFace:
            return PoseTestReading(outcome: .noFace, yawDegrees: nil, pitchDegrees: nil)
        case .tooDark:
            return PoseTestReading(outcome: .tooDark, yawDegrees: nil, pitchDegrees: nil)
        case .inUseByAnotherApp:
            return PoseTestReading(outcome: .inUseByAnotherApp, yawDegrees: nil, pitchDegrees: nil)
        case .notAuthorized:
            return PoseTestReading(outcome: .notAuthorized, yawDegrees: nil, pitchDegrees: nil)
        case .cancelled:
            return PoseTestReading(outcome: .unavailable("Cancelled"), yawDegrees: nil, pitchDegrees: nil)
        case .unavailable(let reason):
            return PoseTestReading(outcome: .unavailable(reason), yawDegrees: nil, pitchDegrees: nil)
        }
    }
}

// MARK: - FrameCollector

/// Delegate for one burst capture attempt. Supports arming repeatedly to grab
/// settled frames while the session stays warm.
private final class FrameCollector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var semaphore = DispatchSemaphore(value: 0)
    private var acceptAfterNanos: UInt64 = 0
    private var latestFrame: CMSampleBuffer?
    private var awaitingFrame = false
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func arm(settleDelay: TimeInterval) {
        lock.lock()
        semaphore = DispatchSemaphore(value: 0)
        latestFrame = nil
        awaitingFrame = !cancelled
        acceptAfterNanos = DispatchTime.now().uptimeNanoseconds + UInt64(max(0, settleDelay) * 1_000_000_000)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let shouldSignal = awaitingFrame
        awaitingFrame = false
        cancelled = true
        let sem = semaphore
        lock.unlock()
        if shouldSignal { sem.signal() }
    }

    /// Blocks the calling (work) queue until a frame captured after `acceptAfterNanos`
    /// arrives, the attempt is cancelled, or the timeout passes. On timeout, returns
    /// the latest unsettled frame if one arrived.
    func waitForFrame(timeout: TimeInterval) -> CMSampleBuffer? {
        lock.lock()
        let sem = semaphore
        lock.unlock()
        _ = sem.wait(timeout: .now() + timeout)
        lock.lock()
        defer { lock.unlock() }
        awaitingFrame = false
        return cancelled ? nil : latestFrame
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        lock.lock()
        guard awaitingFrame, !cancelled else {
            lock.unlock()
            return
        }
        latestFrame = sampleBuffer
        var semToSignal: DispatchSemaphore?
        if DispatchTime.now().uptimeNanoseconds >= acceptAfterNanos {
            awaitingFrame = false
            semToSignal = semaphore
        }
        lock.unlock()
        semToSignal?.signal()
    }
}
