//
//  cascade_tvOSApp.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import AVFoundation
import SwiftUI

@main
struct cascade_tvOSApp: App {
    @StateObject private var sessionStore = SessionStore(restoreOnLaunch: false)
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
