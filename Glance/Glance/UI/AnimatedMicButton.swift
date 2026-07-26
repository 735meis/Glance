//
//  AnimatedMicButton.swift
//  Glance
//

import SwiftUI

struct AnimatedMicButton: View {
    enum Phase: Equatable {
        case ready
        case listening
        case processing

        var title: String {
            switch self {
            case .ready:
                "TAP ANYWHERE"
            case .listening:
                "LISTENING…"
            case .processing:
                "THINKING…"
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .ready:
                "Ask Glance"
            case .listening:
                "Glance is listening"
            case .processing:
                "Glance is thinking"
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var auraExpanded = false
    @State private var loaderRotating = false
    @State private var titleBreathing = false

    let phase: Phase
    let diameter: CGFloat

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                if phase == .listening {
                    listeningAura
                        .transition(.scale.combined(with: .opacity))
                }

                liquidGlassCore

                ZStack {
                    if phase == .processing {
                        processingLoader
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Image(systemName: "mic.fill")
                            .font(.system(
                                size: diameter * 0.25,
                                weight: .semibold
                            ))
                            .foregroundStyle(.white)
                            .shadow(color: .white.opacity(0.72), radius: 12)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(
                    .spring(response: 0.4, dampingFraction: 0.75),
                    value: phase
                )
            }
            .frame(width: diameter, height: diameter)

            Text(phase.title)
                .font(.largeTitle.weight(.black))
                .fontWidth(.condensed)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.72)
                .lineLimit(1)
                .opacity(
                    phase == .processing && !reduceMotion
                        ? (titleBreathing ? 1 : 0.4)
                        : 1
                )
                .shadow(
                    color: .white.opacity(
                        phase == .processing && titleBreathing ? 0.82 : 0.42
                    ),
                    radius: phase == .processing ? 14 : 7
                )
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: 1.05)
                            .repeatForever(autoreverses: true),
                    value: titleBreathing
                )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.accessibilityLabel)
        .onAppear(perform: restartAnimations)
        .onChange(of: phase) { _, _ in
            restartAnimations()
        }
        .onChange(of: reduceMotion) { _, _ in
            restartAnimations()
        }
    }

    private var listeningAura: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(.ultraThinMaterial)
                    .mask {
                        Circle()
                            .stroke(lineWidth: 10 - CGFloat(index * 2))
                    }
                    .overlay {
                        Circle()
                            .stroke(
                                .white.opacity(0.5 - Double(index) * 0.1),
                                lineWidth: 1.4
                            )
                    }
                    .scaleEffect(
                        reduceMotion
                            ? 1.05 + CGFloat(index) * 0.08
                            : (auraExpanded ? 1.42 : 0.94)
                    )
                    .opacity(
                        reduceMotion
                            ? 0.3
                            : (auraExpanded ? 0 : 0.58)
                    )
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeOut(duration: 1.8)
                                .repeatForever(autoreverses: false)
                                .delay(Double(index) * 0.46),
                        value: auraExpanded
                    )
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }

    private var liquidGlassCore: some View {
        Circle()
            .fill(.black.opacity(0.74))
            .background(.ultraThinMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                .white,
                                .white.opacity(0.18),
                                .white.opacity(0.7),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2.4
                    )
            }
            .overlay {
                Circle()
                    .trim(from: 0.6, to: 0.78)
                    .stroke(
                        .white.opacity(0.94),
                        style: StrokeStyle(
                            lineWidth: 7,
                            lineCap: .round
                        )
                    )
                    .rotationEffect(.degrees(26))
                    .blur(radius: 1.3)
                    .padding(9)
            }
            .shadow(color: .white.opacity(0.58), radius: 13)
            .shadow(color: .black.opacity(0.92), radius: 30, y: 18)
            .frame(width: diameter, height: diameter)
    }

    private var processingLoader: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.12), lineWidth: 8)

            Circle()
                .trim(from: 0.06, to: 0.8)
                .stroke(
                    AngularGradient(
                        colors: [
                            .clear,
                            .white.opacity(0.28),
                            .white,
                            .white.opacity(0.52),
                            .clear,
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(
                        lineWidth: 9,
                        lineCap: .round
                    )
                )
                .rotationEffect(
                    reduceMotion
                        ? .degrees(35)
                        : .degrees(loaderRotating ? 360 : 0)
                )
                .shadow(color: .white.opacity(0.85), radius: 10)
                .animation(
                    reduceMotion
                        ? nil
                        : .linear(duration: 1.05)
                            .repeatForever(autoreverses: false),
                    value: loaderRotating
                )

            Circle()
                .fill(.ultraThinMaterial)
                .padding(diameter * 0.12)
                .overlay {
                    Image(systemName: "sparkles")
                        .font(.system(
                            size: diameter * 0.19,
                            weight: .bold
                        ))
                        .foregroundStyle(.white)
                        .shadow(color: .white.opacity(0.8), radius: 10)
                }
        }
        .padding(diameter * 0.13)
        .allowsHitTesting(false)
    }

    private func restartAnimations() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            auraExpanded = false
            loaderRotating = false
            titleBreathing = false
        }

        guard !reduceMotion else { return }
        DispatchQueue.main.async {
            auraExpanded = phase == .listening
            loaderRotating = phase == .processing
            titleBreathing = phase == .processing
        }
    }
}

#Preview("Animated states") {
    ZStack {
        Color.black.ignoresSafeArea()

        AnimatedMicButton(
            phase: .processing,
            diameter: 260
        )
        .padding(40)
    }
    .environment(\.colorScheme, .dark)
}
