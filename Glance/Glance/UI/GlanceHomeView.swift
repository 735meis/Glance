//
//  GlanceHomeView.swift
//  Glance
//

import AVFoundation
import SwiftUI

struct GlanceHomeView: View {
    @StateObject private var viewModel: GlanceHomeViewModel

    private let cameraSession: AVCaptureSession?

    init(
        engine: any GlanceEngineProtocol = MockGlanceEngine(),
        cameraSession: AVCaptureSession? = nil,
        captureFrame: @escaping @MainActor () -> CapturedFrame? = {
            MockCapturedFrame.make()
        }
    ) {
        _viewModel = StateObject(
            wrappedValue: GlanceHomeViewModel(
                engine: engine,
                captureFrame: captureFrame
            )
        )
        self.cameraSession = cameraSession
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                controls
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                    .padding(.bottom, 18)
                    .background(Color.black)
            }
        }
    }

    private var preview: some View {
        ZStack {
            CameraPreviewView(session: cameraSession)

            if cameraSession == nil {
                rehearsalPlaceholder
            }

            LinearGradient(
                colors: [.black.opacity(0.62), .clear, .black.opacity(0.48)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: 12) {
                statusPill
                    .padding(.top, 18)

                Spacer()

                if case let .answer(text) = viewModel.state {
                    answerCard(text)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            guard case .answer = viewModel.state else { return }
            viewModel.startFreshCapture()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(previewAccessibilityLabel)
        .accessibilityHint(previewAccessibilityHint)
        .accessibilityAddTraits(previewAccessibilityTraits)
        .accessibilityAction(named: "Start a new capture") {
            guard case .answer = viewModel.state else { return }
            viewModel.startFreshCapture()
        }
    }

    private var rehearsalPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.16, blue: 0.17),
                    Color(red: 0.03, green: 0.05, blue: 0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: "viewfinder")
                .font(.system(.largeTitle, design: .rounded, weight: .thin))
                .foregroundStyle(.white.opacity(0.32))
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch viewModel.state {
        case .ready, .answer:
            EmptyView()
        case .listening:
            StatePill(
                title: "Listening",
                accessibilityLabel: "Listening",
                systemImage: "waveform",
                showsProgress: false,
                isAnimated: true
            )
        case .processing:
            StatePill(
                title: "Finding a clear answer…",
                accessibilityLabel: "Processing on device. Finding a clear answer.",
                systemImage: nil,
                showsProgress: true,
                isAnimated: true
            )
        }
    }

    private func answerCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Answer", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(Color(red: 0.52, green: 1, blue: 0.78))

            Text(text)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("Tap the camera for a new capture.")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.78))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Answer. \(text). Tap the camera for a new capture.")
    }

    private var controls: some View {
        VStack(spacing: 12) {
            Button {
                viewModel.ask()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: primaryButtonIcon)
                        .font(.title2.weight(.bold))
                        .accessibilityHidden(true)

                    Text(primaryButtonTitle)
                        .font(.title2.weight(.bold))
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, minHeight: 76)
                .foregroundStyle(.black)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.state.isBusy)
            .opacity(viewModel.state.isBusy ? 0.48 : 1)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.7)
                    .onEnded { _ in
                        viewModel.ask(using: .voice)
                    }
            )
            .accessibilityLabel(primaryAccessibilityLabel)
            .accessibilityHint("Double tap to activate. Long press to ask by voice.")
            .accessibilityAction(named: "Ask by voice") {
                viewModel.ask(using: .voice)
            }

            Text("Hold to ask by voice")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.78))
                .accessibilityHidden(true)
        }
    }

    private var primaryButtonTitle: String {
        switch viewModel.state {
        case .ready:
            "Ask"
        case .listening:
            "Listening…"
        case .processing:
            "Thinking…"
        case .answer:
            "Ask a follow-up"
        }
    }

    private var primaryButtonIcon: String {
        switch viewModel.state {
        case .ready, .answer:
            "sparkles"
        case .listening:
            "waveform"
        case .processing:
            "ellipsis"
        }
    }

    private var primaryAccessibilityLabel: String {
        switch viewModel.state {
        case .ready:
            "Ask Glance a question"
        case .listening:
            "Listening"
        case .processing:
            "Processing"
        case .answer:
            "Ask Glance a follow-up question"
        }
    }

    private var previewAccessibilityLabel: String {
        if case .answer = viewModel.state {
            return "Camera preview. New capture"
        }
        return "Camera preview"
    }

    private var previewAccessibilityHint: String {
        if case .answer = viewModel.state {
            return "Double tap to clear the answer and start a new capture."
        }
        return "Point the camera at the item you want help with."
    }

    private var previewAccessibilityTraits: AccessibilityTraits {
        if case .answer = viewModel.state {
            return .isButton
        }
        return []
    }
}

private struct StatePill: View {
    let title: String
    let accessibilityLabel: String
    let systemImage: String?
    let showsProgress: Bool
    let isAnimated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 10) {
            if showsProgress {
                ProgressView()
                    .tint(.black)
                    .accessibilityHidden(true)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }

            Text(title)
        }
            .font(.headline)
            .foregroundStyle(.black)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.white, in: Capsule())
            .scaleEffect(pulse ? 1.04 : 1)
            .animation(
                isAnimated && !reduceMotion
                    ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true)
                    : nil,
                value: pulse
            )
            .onAppear {
                pulse = isAnimated && !reduceMotion
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
    }
}
