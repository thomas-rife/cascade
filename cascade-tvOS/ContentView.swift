//
//  ContentView.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var sessionStore: SessionStore

    var body: some View {
        Group {
            if sessionStore.activeServer == nil {
                TVServerConnectView()
            } else if !sessionStore.isAuthenticated {
                TVLoginView()
            } else {
                TVMainTabView()
            }
        }
        .buttonStyle(.card)
        .task {
            sessionStore.restorePersistedSessionIfNeeded()
        }
    }
}

extension View {
    // CardButtonStyle supplies the focus motion but leaves padding to the label.
    func tvActionLabel() -> some View {
        padding(.horizontal, 24)
            .padding(.vertical, 14)
    }
}

#Preview {
    ContentView()
        .environmentObject(SessionStore())
        .environmentObject(SettingsStore())
}
