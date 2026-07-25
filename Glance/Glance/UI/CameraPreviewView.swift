//
//  CameraPreviewView.swift
//  Glance
//

import AVFoundation
import SwiftUI
import UIKit

/// The single visual seam between the UI and the capture module.
///
/// Pass the session exposed by `CameraSessionManager` once that module lands.
/// A nil session intentionally renders the rehearsal placeholder used by the
/// mock-engine build and SwiftUI previews.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession?

    init(session: AVCaptureSession? = nil) {
        self.session = session
    }

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        guard uiView.previewLayer.session !== session else { return }
        uiView.previewLayer.session = session
    }
}

final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.04, green: 0.07, blue: 0.08, alpha: 1)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
