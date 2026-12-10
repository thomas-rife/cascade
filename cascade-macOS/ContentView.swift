//
//  ContentView.swift
//  cascade-macOS
//
//  Created by Thomas Rife on 11/25/26.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var sessionStore: SessionStore

    var body: some View {
        Group {
            if sessionStore.activeServer == nil {
                MacServerConnectView()
            } else if !sessionStore.isAuthenticated {
                MacLoginView()
            } else {
                MacMainTabView()
            }
        }
        .buttonStyle(.card)
        .task {
            sessionStore.restorePersistedSessionIfNeeded()
        }
    }
}

#Preview {
    ContentView()
}
