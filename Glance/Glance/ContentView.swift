//
//  ContentView.swift
//  Glance
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = DemoCameraSessionController()

    var body: some View {
        GlanceHomeView(cameraSession: camera.previewSession)
            .onAppear {
                camera.start()
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    camera.start()
                case .inactive, .background:
                    camera.stop()
                @unknown default:
                    break
                }
            }
    }
}
