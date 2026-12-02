//
//  CameraSampler.swift
//  Blink
//
//  Steps B and C: a duty-cycled, one-frame camera check followed by on-device
//  Vision face and head-pose analysis.
//
//  Each check builds a brand-new AVCaptureSession, runs it only until one
//  frame captured after exposure settles (~350 ms) arrives, then stops it and
//  removes its input and output. Nothing camera-related is kept between checks,
//  so the camera hardware (and its green LED) is fully off between polls.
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

enum AttentionCheckResult: Sendable, Equatable {
    /// A face is looking at the screen (yaw/pitch in radians).
    case attention(yaw: Double, pitch: Double?)
    /// One or more faces found, but none facing the screen.
    case lookingAway(yaw: Double?, pitch: Double?)
    /// The frame had no face in it.
    case noFace
    /// The check was cancelled (e.g. the app was paused mid-capture).
    case cancelled
    /// The app doesn't have camera permission.
    case notAuthorized
    /// No camera found, camera busy, no frame delivered, or Vision failed.
    case unavailable(String)
}

final class CameraSampler: @unchecked Sendable {
    // MARK: Attention thresholds

    /// ±0.45 rad ≈ ±25.8°: head turned left or right.
    static let maxYaw: Double = 0.45
    /// ±0.5 rad ≈ ±28.6°: head tilted up or down. A bit looser than yaw because a
    /// laptop camera sits above the screen, so someone reading the lower half
    /// of the display shows a noticeable downward pitch.
    static let maxPitch: Double = 0.5
    /// How long to let auto-exposure and white balance settle after the session starts.
    static let exposureSettleDelay: TimeInterval = 0.35
    /// Give up on a frame after this long (on top of the settle delay).
    static let frameTimeout: TimeInterval = 2.0
    /// External webcams and iPhones (Continuity Camera) take longer to start
    /// streaming and to settle their exposure than the built-in camera.
    static let externalSettleDelay: TimeInterval = 0.8
    static let externalFrameTimeout: TimeInterval = 5.0

    // MARK: Queues & state

    private let workQueue = DispatchQueue(label: "app.blink.camera.work", qos: .utility)
    private let frameQueue = DispatchQueue(label: "app.blink.camera.frames", qos: .utility)

    /// Protects `activeCollector`. It is the only state shared across threads.
    private let lock = NSLock()
    private var activeCollector: FrameCollector?

    // MARK: Public API

    /// Captures one frame and analyses it. Safe to call from any actor; the
    /// work happens on the private serial queue, so calls never overlap.
    ///
    /// - Parameter cameraID: `AVCaptureDevice.uniqueID` of the camera to use,
    ///   or `nil` for whichever camera macOS prefers right now (this follows
    ///   a closed lid, an external display's webcam, or a nearby iPhone).
    func check(cameraID: String? = nil) async -> AttentionCheckResult {
        await withCheckedContinuation { (continuation: CheckedContinuation<AttentionCheckResult, Never>) in
            workQueue.async {
                continuation.resume(returning: self.performCheck(cameraID: cameraID))
            }
        }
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

    private func performCheck(cameraID: String?) -> AttentionCheckResult {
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
        if session.canSetSessionPreset(.low) {
            session.sessionPreset = .low
        } else if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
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

        // Power the camera on, let exposure settle, grab one frame.
        session.startRunning()
        collector.arm(settleDelay: settleDelay)
        let sampleBuffer = collector.waitForFrame(timeout: settleDelay + frameTimeout)

        // Power the camera off and release everything right away.
        session.stopRunning()
        output.setSampleBufferDelegate(nil, queue: nil)
        session.beginConfiguration()
        session.removeOutput(output)
        session.removeInput(input)
        session.commitConfiguration()
        setActiveCollector(nil)

        if collector.isCancelled { return .cancelled }
        guard let sampleBuffer, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return .unavailable("No frame received from camera")
        }
        return analyze(pixelBuffer)
    }

    private func setActiveCollector(_ collector: FrameCollector?) {
        lock.lock()
        activeCollector = collector
        lock.unlock()
    }

    // MARK: Vision (runs on workQueue)

    private func analyze(_ pixelBuffer: CVPixelBuffer) -> AttentionCheckResult {
        let request = VNDetectFaceRectanglesRequest()
        // Revision 3 reports yaw, pitch and roll (macOS 12+).
        request.revision = VNDetectFaceRectanglesRequestRevision3

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return .unavailable("Vision error: \(error.localizedDescription)")
        }

        let faces = request.results ?? []
        guard !faces.isEmpty else { return .noFace }

        var closest: (yaw: Double?, pitch: Double?)?
        for face in faces {
            let yaw = face.yaw?.doubleValue
            let pitch = face.pitch?.doubleValue
            if Self.isFacingScreen(yaw: yaw, pitch: pitch) {
                return .attention(yaw: yaw ?? 0, pitch: pitch)
            }
            // Remember the face closest to facing the screen, to show in the UI.
            if closest == nil || abs(yaw ?? .infinity) < abs(closest?.yaw ?? .infinity) {
                closest = (yaw, pitch)
            }
        }
        return .lookingAway(yaw: closest?.yaw, pitch: closest?.pitch)
    }

    static func isFacingScreen(yaw: Double?, pitch: Double?) -> Bool {
        // Without a yaw value we can't confirm attention, so fail safe (let the display sleep).
        guard let yaw, abs(yaw) <= maxYaw else { return false }
        if let pitch, abs(pitch) > maxPitch { return false }
        return true
    }
}

// MARK: - FrameCollector

/// Delegate for one capture attempt. Keeps the most recent frame and signals
/// once a frame arrives that was captured after the exposure settle delay.
private final class FrameCollector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var acceptAfterNanos: UInt64?
    private var latestFrame: CMSampleBuffer?
    private var finished = false
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func arm(settleDelay: TimeInterval) {
        lock.lock()
        acceptAfterNanos = DispatchTime.now().uptimeNanoseconds + UInt64(settleDelay * 1_000_000_000)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let shouldSignal = !finished
        finished = true
        cancelled = true
        lock.unlock()
        if shouldSignal { semaphore.signal() }
    }

    /// Blocks the calling (work) queue until a settled frame arrives, the
    /// attempt is cancelled, or the timeout passes. On timeout, returns the
    /// latest unsettled frame if there is one.
    func waitForFrame(timeout: TimeInterval) -> CMSampleBuffer? {
        _ = semaphore.wait(timeout: .now() + timeout)
        lock.lock()
        defer { lock.unlock() }
        finished = true
        return cancelled ? nil : latestFrame
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        latestFrame = sampleBuffer
        var shouldSignal = false
        if let acceptAfterNanos, DispatchTime.now().uptimeNanoseconds >= acceptAfterNanos {
            finished = true
            shouldSignal = true
        }
        lock.unlock()
        if shouldSignal { semaphore.signal() }
    }
}
