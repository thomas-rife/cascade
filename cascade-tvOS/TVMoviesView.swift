//
//  TVMoviesView.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import SwiftUI
import JellyfinAPI

private enum TVMovieSortOrder: String, CaseIterable, Identifiable {
    case alphabetical
    case recentlyAdded
    case releaseYear

    var id: Self { self }

    var title: String {
        switch self {
        case .alphabetical: "Alphabetical"
        case .recentlyAdded: "Recently Added"
        case .releaseYear: "Release Year"
        }
    }
}

struct TVMoviesView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var homeStore: HomeStore
    @AppStorage("tvMovieSortOrder") private var sortOrder = TVMovieSortOrder.alphabetical
    @State private var isChoosingSort = false
    @State private var filter = TVLibraryFilter()
    @FocusState private var isSortButtonFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if homeStore.isLoading {
                    ProgressView("Loading Movies...")
                } else if let errorMessage = homeStore.errorMessage {
                    ContentUnavailableView("Unable to Load Movies", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        sortControls
                            .padding(.horizontal, 84)
                            .padding(.top, 16)

                        let movies = filter.apply(to: sortedMovies)
                        if movies.isEmpty, filter.isActive {
                            TVFilteredEmptyView()
                        } else {
                            TVMediaGridView(title: "", items: movies, mediaKind: .movie)
                                .id(sortOrder)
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

    private var sortControls: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 24) {
                Button {
                    isChoosingSort.toggle()
                } label: {
                    Label(sortOrder.title, systemImage: "line.3.horizontal.decrease")
                        .tvActionLabel()
                }
                .focused($isSortButtonFocused)
                .accessibilityLabel("Sort Movies")
                .accessibilityValue(sortOrder.title)

                TVLibraryFilterControls(filter: $filter, genres: TVLibraryFilter.genres(in: homeStore.movies))
            }

            if isChoosingSort {
                HStack(spacing: 24) {
                    ForEach(TVMovieSortOrder.allCases) { order in
                        Button {
                            sortOrder = order
                            isChoosingSort = false
                            isSortButtonFocused = true
                        } label: {
                            Group {
                                if sortOrder == order {
                                    Label(order.title, systemImage: "checkmark")
                                } else {
                                    Text(order.title)
                                }
                            }
                            .tvActionLabel()
                        }
                        .accessibilityAddTraits(order == sortOrder ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private var sortedMovies: [BaseItemDto] {
        switch sortOrder {
        case .recentlyAdded:
            // Jellyfin already returns the library in date-added order.
            homeStore.movies
        case .alphabetical:
            homeStore.movies.sorted(by: titlePrecedes)
        case .releaseYear:
            homeStore.movies.sorted { lhs, rhs in
                let lhsYear = lhs.productionYear ?? Int.min
                let rhsYear = rhs.productionYear ?? Int.min
                if lhsYear != rhsYear { return lhsYear > rhsYear }
                return titlePrecedes(lhs, rhs)
            }
        }
    }

    private func titlePrecedes(_ lhs: BaseItemDto, _ rhs: BaseItemDto) -> Bool {
        (lhs.name ?? "Untitled").localizedCaseInsensitiveCompare(rhs.name ?? "Untitled") == .orderedAscending
    }
}

#Preview {
    TVMoviesView(homeStore: HomeStore())
        .environmentObject(SessionStore())
}
