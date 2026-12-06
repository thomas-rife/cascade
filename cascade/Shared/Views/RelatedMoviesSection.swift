//
//  RelatedMoviesSection.swift
//  cascade
//
//

import JellyfinAPI
import SwiftUI

struct RelatedMoviesSection<Card: View>: View {
    let movie: BaseItemDto
    let genre: String?
    @ViewBuilder let card: (BaseItemDto) -> Card

    @EnvironmentObject private var sessionStore: SessionStore
    @State private var related: [BaseItemDto] = []

    var body: some View {
        // A VStack exists even while empty, so the load task below runs.
        // An empty Group would have no child for the task to attach to.
        VStack(alignment: .leading, spacing: 12) {
            if !related.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("More Like This")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)

                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: spacing) {
                            ForEach(related, id: \.id) { item in
                                card(item)
                            }
                        }
                        #if os(tvOS)
                        .padding(.vertical, 24)
                        #endif
                    }
                    .scrollIndicators(.hidden)
                    #if os(tvOS)
                    .scrollClipDisabled()
                    #endif
                }
            }
        }
        // Keyed on the genre so the detail lookup filling it in triggers one load.
        .task(id: [movie.id, genre, sessionStore.activeAccount?.id]) {
            guard let genre, let service = sessionStore.service,
                  let userID = sessionStore.activeAccount?.userID else { return }
            guard let items = try? await service.fetchRelatedMovies(genre: genre, excluding: movie.id, userID: userID),
                  !Task.isCancelled else { return }
            related = items
        }
    }

    private var spacing: CGFloat {
        #if os(tvOS)
        40
        #else
        12
        #endif
    }
}
