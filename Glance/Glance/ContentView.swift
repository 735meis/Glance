//
//  ContentView.swift
//  Glance
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var runtime = GlanceRuntime()

    var body: some View {
        GlanceHomeView(
            cameraSession: runtime.previewSession,
            liveRequest: runtime.performRequest,
            cancelLiveRequest: runtime.cancelRequest,
            stopGuidance: runtime.cancelRequest
        )
            .onAppear {
                runtime.start()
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
