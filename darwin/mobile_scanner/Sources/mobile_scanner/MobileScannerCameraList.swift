//
//  MobileScannerCameraList.swift
//  mobile_scanner
//
//  LMA-3000: lists the cameras an app can open by id, and reports when that list changes.
//

#if os(iOS)
import AVFoundation
import Flutter

/// The cameras the app can open with `start(cameraId:)`.
enum MobileScannerCameraList {
    /// Every video camera the system reports: the built-in ones, plus external ones on iOS 17 and later.
    /// Suspended devices (for example the built-in camera of a Mac with its lid closed) are included;
    /// `showsPicture` tells them apart.
    static func devices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInDualCamera]
        if #available(iOS 13.0, *) {
            types.append(contentsOf: [.builtInDualWideCamera, .builtInTripleCamera])
        }
        if #available(iOS 17.0, *) {
            types.append(.external)
        }

        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    }

    /// False when the device is suspended and delivers no picture. `isSuspended` exists from iOS 14.
    static func showsPicture(_ device: AVCaptureDevice) -> Bool {
        if #available(iOS 14.0, *) {
            return !device.isSuspended
        }
        return true
    }

    /// The `CameraFacing` raw value: 0 front, 1 back, 2 external, -1 unknown.
    static func kind(_ device: AVCaptureDevice) -> Int {
        if #available(iOS 17.0, *), device.deviceType == .external {
            return 2
        }

        switch device.position {
        case .front: return 0
        case .back: return 1
        default: return -1
        }
    }

    static func describe(_ device: AVCaptureDevice) -> [String: Any] {
        return [
            "id": device.uniqueID,
            "name": device.localizedName,
            "kind": kind(device),
            "showsPicture": showsPicture(device),
        ]
    }

    static func list() -> [[String: Any]] {
        return devices().map(describe)
    }
}

/// Sends the camera list whenever a camera is connected or disconnected, or a camera's `isSuspended` changes.
/// It works without a capture session.
class CameraListStreamHandler: NSObject, FlutterStreamHandler {
    /// One handler, so `listCameras` can reach the active listener.
    static let shared = CameraListStreamHandler()

    private var eventSink: FlutterEventSink?
    private var connectionObservers: [NSObjectProtocol] = []
    // Kept as AnyObject because NSKeyValueObservation of `isSuspended` is only valid from iOS 14.
    private var suspensionObservations: [AnyObject] = []
    private var lastSent: [[String: Any]] = []

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events

        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            connectionObservers.append(NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            })
        }

        // The app asks for the list with `listCameras`; start from that state so only changes are sent.
        lastSent = MobileScannerCameraList.list()
        observeSuspension(of: MobileScannerCameraList.devices())
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        connectionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        connectionObservers = []
        suspensionObservations = []
        eventSink = nil
        lastSent = []
        return nil
    }

    /// Called when the app lists cameras. On first launch the stream may have started before the permission prompt
    /// was answered, so it watched no cameras; look again and send a change only if the list differs.
    func rearm() {
        refresh()
    }

    private func observeSuspension(of devices: [AVCaptureDevice]) {
        suspensionObservations = []

        guard #available(iOS 14.0, *) else {
            return
        }

        for device in devices {
            suspensionObservations.append(device.observe(\.isSuspended, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh() }
            })
        }
    }

    /// Sends the list when it differs from the last one sent; one change often arrives as several notifications.
    private func refresh() {
        guard let sink = eventSink else {
            return
        }

        let devices = MobileScannerCameraList.devices()
        observeSuspension(of: devices)

        let list = devices.map(MobileScannerCameraList.describe)
        if NSArray(array: list).isEqual(to: lastSent) {
            return
        }

        lastSent = list
        sink(list)
    }
}
#endif
