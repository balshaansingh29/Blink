//
//  CameraCatalog.swift
//  Blink
//
//  Discovers the cameras Blink can use: the built-in camera, external webcams
//  and Continuity Camera (iPhone). The list updates when cameras are plugged
//  in or out.
//

import AVFoundation
import Foundation
import Observation

struct CameraOption: Identifiable, Equatable, Sendable {
    enum Kind: Sendable {
        case builtIn, external, continuity
    }

    /// `AVCaptureDevice.uniqueID`
    let id: String
    let name: String
    let kind: Kind

    var symbol: String {
        switch kind {
        case .builtIn: return "laptopcomputer"
        case .external: return "web.camera"
        case .continuity: return "iphone"
        }
    }
}

@MainActor
@Observable
final class CameraCatalog {
    private(set) var options: [CameraOption] = []
    /// The camera macOS would pick right now (it accounts for a closed lid,
    /// a nearby iPhone, and so on). Used when the selection is "Automatic".
    private(set) var preferredID: String? = nil

    @ObservationIgnored private let discovery: AVCaptureDevice.DiscoverySession
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        refresh()

        let names: [Notification.Name] = [
            AVCaptureDevice.wasConnectedNotification,
            AVCaptureDevice.wasDisconnectedNotification,
        ]
        for name in names {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
            observers.append(token)
        }
    }

    /// Display name of the camera "Automatic" currently resolves to.
    var preferredName: String? {
        guard let id = preferredID else { return options.first?.name }
        return options.first { $0.id == id }?.name ?? options.first?.name
    }

    func option(withID id: String) -> CameraOption? {
        options.first { $0.id == id }
    }

    func refresh() {
        let found = discovery.devices.map { device -> CameraOption in
            let kind: CameraOption.Kind
            switch device.deviceType {
            case .continuityCamera: kind = .continuity
            case .external: kind = .external
            default: kind = .builtIn
            }
            return CameraOption(id: device.uniqueID, name: device.localizedName, kind: kind)
        }
        let sorted = found.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return Self.rank(lhs.kind) < Self.rank(rhs.kind) }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        if sorted != options { options = sorted }

        let preferred = AVCaptureDevice.systemPreferredCamera?.uniqueID
        if preferred != preferredID { preferredID = preferred }
    }

    private static func rank(_ kind: CameraOption.Kind) -> Int {
        switch kind {
        case .builtIn: return 0
        case .external: return 1
        case .continuity: return 2
        }
    }
}
