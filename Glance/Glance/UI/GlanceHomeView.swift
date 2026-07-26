//
//  GlanceHomeView.swift
//  Glance
//

import AVFoundation
import SwiftUI

struct GlanceHomeView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var viewModel: GlanceHomeViewModel

    private let cameraSession: AVCaptureSession?
    private let selectedVoiceName: String
    private let selectNextVoice: @MainActor () -> Void

    init(
        engine: any GlanceEngineProtocol = MockGlanceEngine(),
        cameraSession: AVCaptureSession? = nil,
        captureFrame: @escaping @MainActor () -> CapturedFrame? = {
            MockCapturedFrame.make()
        },
        liveRequest: GlanceHomeViewModel.LiveRequest? = nil,
        cancelLiveRequest: @escaping @MainActor () -> Void = {},
        stopGuidance: @escaping @MainActor () -> Void = {},
        registerVoiceControl: @escaping GlanceHomeViewModel.VoiceControlRegistration = { _ in },
        selectedVoiceName: String = "Default",
        selectNextVoice: @escaping @MainActor () -> Void = {}
    ) {
        _viewModel = StateObject(
            wrappedValue: GlanceHomeViewModel(
                engine: engine,
                captureFrame: captureFrame,
                liveRequest: liveRequest,
                cancelLiveRequest: cancelLiveRequest,
                stopGuidance: stopGuidance,
                registerVoiceControl: registerVoiceControl
            )
        )
        self.cameraSession = cameraSession
        self.selectedVoiceName = selectedVoiceName
        self.selectNextVoice = selectNextVoice
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                cameraBackground

                switch viewModel.state {
                case .ready:
                    readyState(in: proxy)
                        .transition(.scale.combined(with: .opacity))
                case .listening:
                    activeState(
                        phase: .listening,
                        subtitle: "Ask your question",
                        in: proxy
                    )
                    .transition(.scale.combined(with: .opacity))
                case .followUp:
                    activeState(
                        phase: .listening,
                        subtitle: "Ask a follow-up",
                        in: proxy
                    )
                    .transition(.scale.combined(with: .opacity))
                case .processing:
                    activeState(
                        phase: .processing,
                        subtitle: "Processing your image",
                        in: proxy
                    )
                    .transition(.scale.combined(with: .opacity))
                case let .answer(text):
                    answerState(text, in: proxy)
                        .transition(
                            .move(edge: .bottom)
                                .combined(with: .scale(scale: 0.96))
                                .combined(with: .opacity)
                        )
                case let .guiding(instruction):
                    guidanceState(instruction, in: proxy)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                VStack {
                    voiceControls
                        .padding(.top, max(proxy.safeAreaInsets.top, 12))
                    Spacer()
                }
                .padding(.horizontal, 16)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .animation(
            .spring(response: 0.4, dampingFraction: 0.75),
            value: viewModel.state
        )
        .statusBarHidden()
        .onAppear {
            viewModel.activateVoiceControl()
        }
    }

    private var voiceControls: some View {
        Button {
            selectNextVoice()
        } label: {
            Label(selectedVoiceName, systemImage: "person.wave.2.fill")
                .font(.caption.weight(.black))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .foregroundStyle(.white)
                .background(.black.opacity(0.78), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().stroke(.white.opacity(0.72), lineWidth: 1.5)
                }
        }
        .buttonStyle(PressableScaleButtonStyle())
        .accessibilityLabel("Change speaking voice. Current voice \(selectedVoiceName)")
        .accessibilityHint("Selects the next available English voice.")
        .environment(\.colorScheme, .dark)
    }

    private var cameraBackground: some View {
        ZStack {
            CameraPreviewView(session: cameraSession)

            if cameraSession == nil {
                SimulatorCameraBackdrop()
            }
        }
        .scaleEffect(1.08)
        .blur(radius: backgroundBlur)
        .overlay(Color.black.opacity(backgroundDim))
        .accessibilityHidden(true)
    }

    private var backgroundBlur: CGFloat {
        switch viewModel.state {
        case .ready:
            4
        case .listening, .followUp, .processing, .guiding:
            9
        case .answer:
            6
        }
    }

    private var backgroundDim: Double {
        switch viewModel.state {
        case .ready:
            0.32
        case .listening, .followUp, .processing:
            0.58
        case .answer:
            0.46
        case .guiding:
            0.66
        }
    }

    private func readyState(in proxy: GeometryProxy) -> some View {
        Button {
            viewModel.handleScreenTap()
        } label: {
            VStack(spacing: 0) {
                Spacer()

                AnimatedMicButton(
                    phase: .ready,
                    diameter: min(proxy.size.width * 0.82, 350)
                )
                .accessibilityHidden(true)
                .padding(.bottom, max(proxy.safeAreaInsets.bottom, 20))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .padding(.horizontal, 24)
        }
        .buttonStyle(PressableScaleButtonStyle())
        .accessibilityLabel("Ask Glance a question")
        .accessibilityHint("Double tap anywhere to start listening.")
        .accessibilityAction(named: "Ask by voice") {
            viewModel.ask(using: .voice)
        }
    }

    private func activeState(
        phase: AnimatedMicButton.Phase,
        subtitle: String,
        in proxy: GeometryProxy
    ) -> some View {
        VStack(spacing: 0) {
            Spacer()

            AnimatedMicButton(
                phase: phase,
                diameter: min(proxy.size.width * 0.64, 280)
            )
            .transition(.scale.combined(with: .opacity))

            Text(subtitle)
                .font(.headline)
                .foregroundStyle(.white.opacity(0.76))
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .accessibilityHidden(true)

            Spacer()
                .frame(height: max(proxy.safeAreaInsets.bottom + 64, 90))
        }
        .padding(.horizontal, 24)
    }

    private func answerState(_ text: String, in proxy: GeometryProxy) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer()
                    .frame(height: max(proxy.size.height * 0.27, 170))

                answerActions

                AnswerSheet(text: text)
                    .transition(
                        .move(edge: .bottom)
                            .combined(with: .opacity)
                    )
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.bottom, max(proxy.safeAreaInsets.bottom, 18))
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var answerActions: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 18) {
                newScanButton
                askMoreButton
            }
        } else {
            HStack(spacing: 28) {
                newScanButton
                askMoreButton
            }
        }
    }

    private var newScanButton: some View {
        GlassActionButton(
            title: "NEW\nSCAN",
            systemImage: "camera.viewfinder",
            diameter: dynamicTypeSize.isAccessibilitySize ? 174 : 146
        ) {
            viewModel.startFreshCapture()
        }
        .accessibilityLabel("New scan")
        .accessibilityHint("Clears this answer and returns to the camera.")
    }

    private var askMoreButton: some View {
        GlassActionButton(
            title: "ASK\nMORE?",
            systemImage: "mic.fill",
            diameter: dynamicTypeSize.isAccessibilitySize ? 174 : 146
        ) {
            viewModel.ask(using: .voice)
        }
        .accessibilityLabel("Ask more")
        .accessibilityHint("Asks a follow-up question using the same camera frame.")
    }

    private func guidanceState(_ instruction: String, in proxy: GeometryProxy) -> some View {
        ScrollView {
            VStack(spacing: 26) {
                Spacer()
                    .frame(height: max(proxy.safeAreaInsets.top + 36, 70))

                Label("GUIDING…", systemImage: "location.north.fill")
                    .font(.largeTitle.weight(.black))
                    .fontWidth(.condensed)
                    .foregroundStyle(.white)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Guiding")

                Spacer()
                    .frame(height: max(proxy.size.height * 0.16, 90))

                GuidanceInstructionCard(instruction: instruction)

                Button {
                    viewModel.stopGuidanceSession()
                } label: {
                    Label("STOP GUIDANCE", systemImage: "stop.fill")
                        .font(.title2.weight(.black))
                        .fontWidth(.condensed)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .foregroundStyle(.black)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(PressableScaleButtonStyle())
                .accessibilityLabel("Stop guidance")
                .accessibilityHint("Ends the guidance session and returns to the camera.")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, max(proxy.safeAreaInsets.bottom, 20))
        }
        .scrollIndicators(.hidden)
    }
}

private struct GlassActionButton: View {
    let title: String
    let systemImage: String
    let diameter: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                GlassOrb()

                VStack(spacing: 7) {
                    Image(systemName: systemImage)
                        .font(.title3.weight(.semibold))
                        .accessibilityHidden(true)

                    Text(title)
                        .font(.title2.weight(.black))
                        .fontWidth(.condensed)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(PressableScaleButtonStyle())
    }
}

private struct GuidanceInstructionCard: View {
    let instruction: String

    var body: some View {
        Text(instruction)
            .font(.largeTitle.weight(.black))
            .fontWidth(.condensed)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(28)
            .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 38, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 38, style: .continuous)
                    .stroke(.white.opacity(0.82), lineWidth: 2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Guidance instruction. \(instruction)")
    }
}

private struct GlassOrb: View {
    var body: some View {
        Circle()
            .fill(.black.opacity(0.72))
            .background(.ultraThinMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.22), .white],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2.2
                    )
            }
            .overlay {
                Circle()
                    .trim(from: 0.58, to: 0.78)
                    .stroke(
                        .white.opacity(0.9),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .rotationEffect(.degrees(28))
                    .blur(radius: 1.5)
                    .padding(8)
            }
            .shadow(color: .white.opacity(0.68), radius: 10)
            .shadow(color: .black.opacity(0.9), radius: 28, y: 16)
    }
}

private struct AnswerSheet: View {
    let text: String

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(.white.opacity(0.38))
                .frame(width: 58, height: 6)
                .accessibilityHidden(true)

            Text(text)
                .font(.largeTitle.weight(.black))
                .fontWidth(.condensed)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 28)
        .padding(.top, 18)
        .padding(.bottom, 42)
        .frame(maxWidth: .infinity, minHeight: 280)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 38, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 38, style: .continuous)
                .stroke(.white.opacity(0.7), lineWidth: 1.4)
        }
        .shadow(color: .white.opacity(0.24), radius: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Answer. \(text)")
    }
}

private struct SimulatorCameraBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(white: 0.16),
                    Color(white: 0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 30) {
                RoundedRectangle(cornerRadius: 28)
                    .fill(.white.opacity(0.06))
                    .frame(width: 260, height: 170)

                Capsule()
                    .fill(.white.opacity(0.08))
                    .frame(width: 200, height: 90)
            }
            .rotationEffect(.degrees(-8))
            .blur(radius: 4)
        }
    }
}

private struct PressableScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

#Preview("Mock Glance flow") {
    GlanceHomeView(
        engine: MockGlanceEngine(delay: .milliseconds(2_400))
    )
    .environment(\.colorScheme, .dark)
}
