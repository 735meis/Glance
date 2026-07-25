//
//  DemoCameraSessionController.swift
//  Glance
//
//  UI-only preview camera used until the Capture module is merged.
//

@preconcurrency import AVFoundation
import Combine
import Foundation

final class DemoCameraSessionController: ObservableObject {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.glance.demo-camera")
    private var isConfigured = false

    var previewSession: AVCaptureSession? {
#if targetEnvironment(simulator)
        nil
#else
        session
#endif
    }

    func start() {
#if targetEnvironment(simulator)
        return
#else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            let session = session
            let sessionQueue = sessionQueue
            AVCaptureDevice.requestAccess(for: .video) { granted in
                guard granted else { return }
                sessionQueue.async {
                    Self.configure(session)
                    guard !session.isRunning else { return }
                    session.startRunning()
                }
            }
        case .denied, .restricted:
            return
        @unknown default:
            return
        }
#endif
    }

    func stop() {
#if !targetEnvironment(simulator)
        let session = session
        sessionQueue.async {
            guard session.isRunning else { return }
            session.stopRunning()
        }
#endif
    }

    private func configureAndStart() {
        let session = session
        let shouldConfigure = !isConfigured
        isConfigured = true

        sessionQueue.async {
            if shouldConfigure {
                Self.configure(session)
            }

            guard !session.isRunning else { return }
            session.startRunning()
        }
    }

    nonisolated private static func configure(_ session: AVCaptureSession) {
        guard session.inputs.isEmpty else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .high

        guard
            let camera = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: .back
            ),
            let input = try? AVCaptureDeviceInput(device: camera),
            session.canAddInput(input)
        else { return }

        session.addInput(input)
    }
}
