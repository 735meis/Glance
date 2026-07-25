//
//  RoadmapNavigationView.swift
//  Glance
//
//  Standalone presentation-only concept. It is intentionally not connected
//  to the production capture, intent, navigation, or engine flow.
//

import SwiftUI

struct RoadmapNavigationView: View {
    let instruction: String

    @ScaledMetric(relativeTo: .largeTitle) private var arrowSize: CGFloat = 132
    @ScaledMetric(relativeTo: .largeTitle) private var instructionSize: CGFloat = 58

    init(instruction: String = "Turn right\nin 50 ft.") {
        self.instruction = instruction
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                    .ignoresSafeArea()

                RoadmapMockCameraFeed()
                    .accessibilityHidden(true)

                ScrollView {
                    VStack(spacing: 30) {
                        HStack {
                            Spacer()

                            RoadmapMapWidget()
                                .frame(
                                    width: min(proxy.size.width * 0.34, 150),
                                    height: min(proxy.size.width * 0.34, 150)
                                )
                                .accessibilityHidden(true)
                        }
                        .padding(.top, max(proxy.safeAreaInsets.top + 14, 28))

                        Spacer(minLength: 12)

                        instructionCard

                        Spacer(minLength: max(proxy.safeAreaInsets.bottom, 24))
                    }
                    .frame(maxWidth: 620)
                    .frame(minHeight: proxy.size.height)
                    .padding(.horizontal, 22)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var instructionCard: some View {
        VStack(spacing: 28) {
            Image(systemName: "arrow.turn.up.right")
                .font(.system(size: arrowSize, weight: .bold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.white)
                .accessibilityHidden(true)

            Text(instruction)
                .font(.system(size: instructionSize, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 440)
        .padding(.horizontal, 28)
        .padding(.vertical, 36)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 46, style: .continuous))
        .background(
            Color.black.opacity(0.38),
            in: RoundedRectangle(cornerRadius: 46, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 46, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.95),
                            .white.opacity(0.22),
                            .white.opacity(0.72)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
        }
        .shadow(color: .white.opacity(0.18), radius: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Navigation instruction. \(spokenInstruction)"
        )
    }

    private var spokenInstruction: String {
        instruction
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "ft.", with: "feet.")
    }
}

private struct RoadmapMapWidget: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(.ultraThinMaterial)

            RoadmapStreetGrid()
                .stroke(.white.opacity(0.16), lineWidth: 5)
                .padding(2)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))

            Image(systemName: "arrow.turn.up.right")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.white)

            Circle()
                .fill(.white)
                .frame(width: 16, height: 16)
                .offset(x: 37, y: -38)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .stroke(.white.opacity(0.72), lineWidth: 1.5)
        }
        .shadow(color: .black.opacity(0.8), radius: 20, y: 10)
        .environment(\.colorScheme, .dark)
    }
}

private struct RoadmapStreetGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()

        for fraction in [0.28, 0.62] {
            let x = rect.width * fraction
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x - rect.width * 0.08, y: rect.height))
        }

        for fraction in [0.24, 0.52, 0.78] {
            let y = rect.height * fraction
            path.move(to: CGPoint(x: 0, y: y))
            path.addCurve(
                to: CGPoint(x: rect.width, y: y + rect.height * 0.08),
                control1: CGPoint(x: rect.width * 0.36, y: y - rect.height * 0.05),
                control2: CGPoint(x: rect.width * 0.72, y: y + rect.height * 0.12)
            )
        }

        return path
    }
}

private struct RoadmapMockCameraFeed: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.white.opacity(0.48), .black],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(spacing: 72) {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.white.opacity(0.2))
                    .frame(width: 135, height: 560)
                    .rotationEffect(.degrees(-5))

                RoundedRectangle(cornerRadius: 18)
                    .fill(.white.opacity(0.14))
                    .frame(width: 150, height: 620)
                    .rotationEffect(.degrees(6))
            }
            .offset(y: -80)

            LinearGradient(
                colors: [.white.opacity(0.24), .black.opacity(0.94)],
                startPoint: .top,
                endPoint: .bottom
            )
            .clipShape(
                Trapezoid()
            )
            .frame(width: 320, height: 520)
            .offset(y: 300)
        }
        .saturation(0)
        .blur(radius: 16)
        .overlay(Color.black.opacity(0.28))
        .ignoresSafeArea()
    }
}

private struct Trapezoid: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.36, y: 0))
            path.addLine(to: CGPoint(x: rect.width * 0.64, y: 0))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
    }
}

#if DEBUG
struct RoadmapNavigationView_Previews: PreviewProvider {
    static var previews: some View {
        RoadmapNavigationView()
            .previewDisplayName("Future Roadmap Navigation")
    }
}
#endif
