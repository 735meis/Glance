//
//  ContentView.swift
//  Glance
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var runtime = GlanceRuntime()
    @State private var showNavigationPopUp = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                GlanceHomeView(
                    cameraSession: runtime.previewSession,
                    liveRequest: runtime.performRequest,
                    cancelLiveRequest: runtime.cancelRequest,
                    stopGuidance: runtime.stopGuidance,
                    registerVoiceControl: runtime.registerVoiceControl,
                    selectedVoiceName: runtime.selectedVoiceName,
                    selectNextVoice: runtime.selectNextVoice
                )

                if
                    showNavigationPopUp,
                    let destination = runtime.activeNavigationDestination
                {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .accessibilityHidden(true)

                    RoadmapNavigationView(
                        destination: destination,
                        navigationManager: runtime.navigationManager,
                        startsNavigation: false,
                        stopNavigation: runtime.stopGuidance
                    )
                    .frame(
                        maxWidth: 430,
                        minHeight: min(proxy.size.height * 0.52, 470),
                        maxHeight: min(proxy.size.height * 0.62, 560)
                    )
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(
                            cornerRadius: 36,
                            style: .continuous
                        )
                    )
                    .clipShape(
                        RoundedRectangle(cornerRadius: 36, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: 36,
                            style: .continuous
                        )
                        .stroke(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.94),
                                    .white.opacity(0.18),
                                    .white.opacity(0.7),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                    }
                    .shadow(color: .black.opacity(0.7), radius: 28, y: 12)
                    .padding(.horizontal, 16)
                    .padding(.bottom, max(proxy.safeAreaInsets.bottom, 16))
                    .transition(
                        .move(edge: .bottom)
                            .combined(with: .scale(scale: 0.94))
                            .combined(with: .opacity)
                    )
                    .zIndex(1)
                }
            }
        }
        .animation(
            .spring(response: 0.4, dampingFraction: 0.82),
            value: showNavigationPopUp
        )
        .onChange(of: runtime.activeNavigationDestination) { _, destination in
            showNavigationPopUp = destination != nil
        }
        .onAppear {
            runtime.start()
            showNavigationPopUp = runtime.activeNavigationDestination != nil
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                runtime.start()
            case .inactive, .background:
                runtime.stop()
            @unknown default:
                break
            }
        }
    }
}
