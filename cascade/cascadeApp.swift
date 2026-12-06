//
//  cascadeApp.swift
//  cascade
//
//  Created by Thomas Rife on 5/30/26.
//

import AVFoundation
import SwiftUI

@main
struct cascadeApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var appDelegate
    #endif
    @StateObject private var sessionStore = SessionStore()
    @StateObject private var settingsStore = SettingsStore()

    init() {
        // The default audio category obeys the silent switch, muting video on a silenced iPhone.
        // Playback also keeps audio going in the background and allows Picture in Picture.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sessionStore)
                .environmentObject(settingsStore)
        }
    }
}
