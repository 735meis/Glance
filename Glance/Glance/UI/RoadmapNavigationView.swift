//
//  RoadmapNavigationView.swift
//  Glance
//

import MapKit
import SwiftUI

struct RoadmapNavigationView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var navigationManager: NavigationManager
    @State private var cameraPosition: MapCameraPosition = .automatic

    private let destination: String
    private let startsNavigation: Bool
    private let stopNavigation: @MainActor () -> Void

    init(
        destination: String = "Starbucks",
        navigationManager: NavigationManager? = nil,
        startsNavigation: Bool = true,
        stopNavigation: @escaping @MainActor () -> Void = {}
    ) {
        self.destination = destination
        self.startsNavigation = startsNavigation
        self.stopNavigation = stopNavigation
        _navigationManager = StateObject(
            wrappedValue: navigationManager ?? NavigationManager()
        )
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                routeMap
                    .frame(height: proxy.size.height * 0.65)

                bottomGuidance
                    .frame(
                        maxWidth: .infinity,
                        minHeight: proxy.size.height * 0.35
                    )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .task(id: destination) {
            if startsNavigation {
                navigationManager.startNavigation(to: destination)
            }
        }
        .onChange(of: navigationManager.activeRoute) { _, route in
            guard let route else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                cameraPosition = .rect(route.polyline.boundingMapRect)
            }
        }
    }

    private var routeMap: some View {
        ZStack(alignment: .topLeading) {
            Map(position: $cameraPosition) {
                UserAnnotation()

                if let coordinate = navigationManager.destinationCoordinate {
                    Marker(
                        navigationManager.destinationName,
                        coordinate: coordinate
                    )
                    .tint(.blue)
                }

                if let route = navigationManager.activeRoute {
                    MapPolyline(route.polyline)
                        .stroke(
                            .blue,
                            style: StrokeStyle(
                                lineWidth: 8,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .accessibilityHidden(true)

            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 86)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            accessibleStepReader
        }
    }

    private var accessibleStepReader: some View {
        Text(accessibilityRouteDescription)
            .font(.system(size: 1))
            .foregroundStyle(.clear)
            .frame(width: 1, height: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityRouteDescription)
            .accessibilitySortPriority(2)
    }

    private var bottomGuidance: some View {
        ScrollView {
            routeInformationCard
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Color.black)
    }

    private var routeInformationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 18) {
                Image(systemName: arrowSymbol)
                    .font(.system(size: arrowSize, weight: .black))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.white)
                    .frame(minWidth: arrowSize)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 8) {
                    Text(navigationManager.currentStep)
                        .font(
                            .system(
                                size: dynamicTypeSize.isAccessibilitySize ? 34 : 42,
                                weight: .black,
                                design: .rounded
                            )
                        )
                        .fontWidth(.condensed)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(routeMetrics)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if navigationManager.state.isLoading {
                ProgressView()
                    .tint(.white)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Calculating Apple Maps route")
            }

            Button(action: stopNavigation) {
                Label("Stop navigation", systemImage: "xmark.circle.fill")
                    .font(.headline.weight(.black))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ends GPS navigation and returns to Glance")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: 34, style: .continuous)
        )
        .background(
            Color.black.opacity(0.72),
            in: RoundedRectangle(cornerRadius: 34, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.96),
                            .white.opacity(0.18),
                            .white.opacity(0.72),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.8
                )
        }
        .shadow(color: .white.opacity(0.13), radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRouteDescription)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var routeMetrics: String {
        let minutes = navigationManager.remainingTravelMinutes
            ?? navigationManager.expectedTravelMinutes
        let distance = navigationManager.remainingDistance
            ?? navigationManager.totalDistance

        let timeText = minutes.map {
            "\($0) \($0 == 1 ? "min" : "mins")"
        } ?? "Calculating time"
        let distanceText = distance.map {
            compactDistance($0)
        } ?? "Calculating distance"
        return "\(timeText) • \(distanceText)"
    }

    private var accessibilityRouteDescription: String {
        "\(navigationManager.currentStep). \(routeMetrics)."
    }

    private var arrowSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 58 : 72
    }

    private var arrowSymbol: String {
        let instruction = navigationManager.currentStep.lowercased()
        if instruction.contains("slight right") {
            return "arrow.up.right"
        }
        if instruction.contains("slight left") {
            return "arrow.up.left"
        }
        if instruction.contains("right") {
            return "arrow.turn.up.right"
        }
        if instruction.contains("left") {
            return "arrow.turn.up.left"
        }
        if instruction.contains("arrive")
            || instruction.contains("destination") {
            return "mappin.and.ellipse"
        }
        return "arrow.up"
    }

    private func compactDistance(_ distance: CLLocationDistance) -> String {
        if distance < 1_000 {
            let feet = max(10, Int((distance * 3.28084 / 10).rounded() * 10))
            return "\(feet) ft"
        }
        return String(format: "%.1f mi", distance / 1_609.344)
    }
}

#Preview("Apple Maps Navigation") {
    RoadmapNavigationView(destination: "Starbucks")
}
