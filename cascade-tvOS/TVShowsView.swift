//
//  TVShowsView.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import SwiftUI

struct TVShowsView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var homeStore: HomeStore
    @State private var filter = TVLibraryFilter()

    var body: some View {
        NavigationStack {
            Group {
                if homeStore.isLoading {
                    ProgressView("Loading Shows...")
                } else if let errorMessage = homeStore.errorMessage {
                    ContentUnavailableView("Unable to Load Shows", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        TVLibraryFilterControls(filter: $filter, genres: TVLibraryFilter.genres(in: homeStore.shows))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 84)
                            .padding(.top, 16)

                        let shows = filter.apply(to: homeStore.shows)
                        if shows.isEmpty, filter.isActive {
                            TVFilteredEmptyView()
                        } else {
                            TVMediaGridView(title: "", items: shows, mediaKind: .show)
                        }
                    }
                }
            }
        }
        .task(id: sessionStore.activeAccount?.id) {
            homeStore.reset()
            await homeStore.load(using: sessionStore)
        }
    }
}

#Preview {
    TVShowsView(homeStore: HomeStore())
        .environmentObject(SessionStore())
}
