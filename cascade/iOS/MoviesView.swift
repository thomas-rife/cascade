//
//  MoviesView.swift
//  cascade
//
//  Created by Thomas Rife on 5/31/26.
//

import SwiftUI
import JellyfinAPI

struct MoviesView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var homeStore: HomeStore

    var body: some View {
        LibraryPosterView(
            title: "Movies",
            emptyMessage: "No movies found.",
            items: homeStore.movies,
            homeStore: homeStore
        ) { movie in
            MoviePosterCard(movie: movie, posterURL: sessionStore.service?.posterURL(for: movie))
        }
    }
}

#Preview {
    MoviesView(homeStore: HomeStore())
        .environmentObject(SessionStore())
}
