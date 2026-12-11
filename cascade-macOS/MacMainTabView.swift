//
//  MacMainTabView.swift
//  cascade
//
//  Created by Thomas Rife on 12/9/26.
//

import SwiftUI

struct MacMainTabView: View {
    @StateObject private var homeStore = HomeStore()

    var body: some View {
        TabView {
            MacHomeView(homeStore: homeStore)
                .tabItem {
                    Label("Home", systemImage: "house")
                }
            TVMoviesView(homeStore: homeStore)
                .tabItem {
                    Label("Movies", systemImage: "film")
                }

            TVShowsView(homeStore: homeStore)
                .tabItem {
                    Label("Shows", systemImage: "tv")
                        .symbolRenderingMode(.monochrome)
                        .environment(\.symbolVariants, .none)
                }
            
//            TVShowsView(homeStore: homeStore)
//                .tabItem {
//                    Label("Favorites", systemImage: "star")
//                }
            
            TVSearchView(homeStore: homeStore)
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }
            
            TVSettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
            

        }
    }
}

#Preview {
    TVMainTabView()
        .environmentObject(SessionStore())
        .environmentObject(SettingsStore())
}
