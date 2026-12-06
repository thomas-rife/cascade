//
//  FavoriteButton.swift
//  cascade
//

import JellyfinAPI
import SwiftUI

/// Toggles the item's Jellyfin favorite flag, matching the playback pills beside it.
struct FavoriteButton: View {
    let item: BaseItemDto
    /// Icon-only, for the row beside Play.
    var compact = false

    @EnvironmentObject private var sessionStore: SessionStore
    @State private var override: Bool?
    @State private var isSaving = false

    private var isFavorite: Bool {
        override ?? (item.userData?.isFavorite == true)
    }

    var body: some View {
        Button {
            Task { await toggle() }
        } label: {
            let symbol = isFavorite ? "star.fill" : "star"
            #if os(iOS)
            if compact {
                PlaybackCircleLabel(systemImage: symbol)
            } else {
                MoviePlaybackPill(title: isFavorite ? "Favorited" : "Favorite", systemImage: symbol)
            }
            #else
            Group {
                if compact {
                    Image(systemName: symbol)
                } else {
                    Label(isFavorite ? "Favorited" : "Favorite", systemImage: symbol)
                }
            }
            .tvActionLabel()
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .tint(.primary)
        #endif
        .disabled(isSaving || item.id == nil)
        .sensoryFeedback(.selection, trigger: override)
        .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Add to Favorites")
        .accessibilityIdentifier("detail.favorite")
    }

    private func toggle() async {
        guard let itemID = item.id, let service = sessionStore.service,
              let userID = sessionStore.activeAccount?.userID else { return }
        let previous = isFavorite
        // Update immediately and roll back if the server rejects the change.
        override = !previous
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await service.setFavorite(itemID: itemID, userID: userID, isFavorite: !previous)
            override = saved
            NotificationCenter.default.post(
                name: .favoriteDidChange, object: nil,
                userInfo: ["itemID": itemID, "isFavorite": saved]
            )
        } catch {
            override = previous
        }
    }
}
