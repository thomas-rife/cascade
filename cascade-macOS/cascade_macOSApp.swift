//
//  cascade_macOSApp.swift
//  cascade-macOS
//
//  Created by Thomas Rife on 11/25/26.
//

import SwiftUI
import Foundation

@main
struct cascade_macOSApp: App {
    @StateObject private var sessionStore = SessionStore(restoreOnLaunch: false)
    @StateObject private var settingsStore = SettingsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sessionStore)
                .environmentObject(settingsStore)
        }
    }
}
