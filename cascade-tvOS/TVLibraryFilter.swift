//
//  TVLibraryFilter.swift
//  cascade-tvOS
//
//  Favorites and genre filters for the Movies and Shows libraries.
//

import JellyfinAPI
import SwiftUI

struct TVLibraryFilter: Equatable {
    var favoritesOnly = false
    var genre: String?
    var watchStatus: WatchStatusFilter?

    var isActive: Bool { favoritesOnly || genre != nil || watchStatus != nil }

    func apply(to items: [BaseItemDto]) -> [BaseItemDto] {
        items.filter { item in
            (!favoritesOnly || item.userData?.isFavorite == true)
                && (genre.map { item.genres?.contains($0) == true } ?? true)
                && (watchStatus?.matches(item) ?? true)
        }
    }

    static func genres(in items: [BaseItemDto]) -> [String] {
        Set(items.flatMap { $0.genres ?? [] })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// The Favorites toggle and a Genre button that expands into a row of genres.
struct TVLibraryFilterControls: View {
    @Binding var filter: TVLibraryFilter
    let genres: [String]

    @State private var isChoosingGenre = false
    @FocusState private var isGenreButtonFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 24) {
                Button {
                    filter.favoritesOnly.toggle()
                } label: {
                    Label("Favorites", systemImage: filter.favoritesOnly ? "star.fill" : "star")
                        .tvActionLabel()
                }
                .accessibilityValue(filter.favoritesOnly ? "On" : "Off")

                // Cycles All → Unwatched → Watched.
                Button {
                    switch filter.watchStatus {
                    case nil: filter.watchStatus = .unwatched
                    case .unwatched: filter.watchStatus = .watched
                    case .watched: filter.watchStatus = nil
                    }
                } label: {
                    Label(
                        filter.watchStatus?.rawValue ?? "Watched & Unwatched",
                        systemImage: filter.watchStatus?.systemImage ?? "circle.lefthalf.filled"
                    )
                    .tvActionLabel()
                }
                .accessibilityLabel("Watch Status")
                .accessibilityValue(filter.watchStatus?.rawValue ?? "All")

                Button {
                    isChoosingGenre.toggle()
                } label: {
                    Label(filter.genre ?? "All Genres", systemImage: "theatermasks")
                        .tvActionLabel()
                }
                .focused($isGenreButtonFocused)
                .disabled(genres.isEmpty)
                .accessibilityLabel("Genre")
                .accessibilityValue(filter.genre ?? "All Genres")
            }

            if isChoosingGenre {
                ScrollView(.horizontal) {
                    HStack(spacing: 24) {
                        ForEach([nil] + genres.map(Optional.some), id: \.self) { genre in
                            Button {
                                filter.genre = genre
                                isChoosingGenre = false
                                isGenreButtonFocused = true
                            } label: {
                                Group {
                                    if filter.genre == genre {
                                        Label(genre ?? "All Genres", systemImage: "checkmark")
                                    } else {
                                        Text(genre ?? "All Genres")
                                    }
                                }
                                .tvActionLabel()
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
        .focusSection()
    }
}

struct TVFilteredEmptyView: View {
    var body: some View {
        ContentUnavailableView("Nothing Matches", systemImage: "line.3.horizontal.decrease",
                               description: Text("Try a different genre or status, or turn off Favorites."))
    }
}
