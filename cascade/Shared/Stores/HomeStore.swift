//
//  HomeStore.swift
//  cascade
//
//  Created by Thomas Rife on 5/31/26.
//

import Foundation
import JellyfinAPI
import Combine

@MainActor
final class HomeStore: ObservableObject {
    @Published var movies: [BaseItemDto] = []
    @Published var shows: [BaseItemDto] = []
    @Published var resumeItems: [BaseItemDto] = []
    @Published var nextUpItems: [BaseItemDto] = []
    @Published var randomMovies: [BaseItemDto] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private var loadedAccountID: String?
    private var favoriteObserver: NSObjectProtocol?
    private var playedObserver: NSObjectProtocol?

    init() {
        // Detail pages toggle favorites without a reference to the store.
        favoriteObserver = NotificationCenter.default.addObserver(
            forName: .favoriteDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let itemID = note.userInfo?["itemID"] as? String,
                  let isFavorite = note.userInfo?["isFavorite"] as? Bool else { return }
            MainActor.assumeIsolated {
                self?.setFavorite(isFavorite, for: itemID)
            }
        }
        playedObserver = NotificationCenter.default.addObserver(
            forName: .playedDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let itemID = note.userInfo?["itemID"] as? String,
                  let isPlayed = note.userInfo?["isPlayed"] as? Bool else { return }
            MainActor.assumeIsolated {
                self?.setPlayed(isPlayed, for: itemID)
            }
        }
    }

    private func setPlayed(_ isPlayed: Bool, for itemID: String) {
        func update(_ items: inout [BaseItemDto]) {
            guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
            var userData = items[index].userData ?? UserItemDataDto()
            userData.isPlayed = isPlayed
            items[index].userData = userData
        }
        update(&movies)
        update(&shows)
    }

    private func setFavorite(_ isFavorite: Bool, for itemID: String) {
        func update(_ items: inout [BaseItemDto]) {
            guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
            var userData = items[index].userData ?? UserItemDataDto()
            userData.isFavorite = isFavorite
            items[index].userData = userData
        }
        update(&movies)
        update(&shows)
    }

    var recentMovies: [BaseItemDto] {
        // Keep Jellyfin's newest-first library order for the Home rail too.
        Array(movies.prefix(10))
    }

    var recentResumeItems: [BaseItemDto] {
        Array(sortedResumeItems.prefix(5))
    }

    var hasMoreResumeItems: Bool {
        sortedResumeItems.count > recentResumeItems.count
    }

    /// Next Up without anything already shown in Continue Watching.
    var visibleNextUpItems: [BaseItemDto] {
        let resumeIDs = Set(resumeItems.compactMap(\.id))
        return nextUpItems.filter { $0.id.map { !resumeIDs.contains($0) } ?? false }
    }

    var sortedResumeItems: [BaseItemDto] {
        resumeItems.sorted { lhs, rhs in
            let lhsDate = lhs.userData?.lastPlayedDate ?? .distantPast
            let rhsDate = rhs.userData?.lastPlayedDate ?? .distantPast
            return lhsDate > rhsDate
        }
    }

    func load(using sessionStore: SessionStore) async {
        guard let service = sessionStore.service, let account = sessionStore.activeAccount else {
            errorMessage = "Missing active session."
            return
        }

        guard loadedAccountID != account.id else { return }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let views = try await service.fetchViews(userID: account.userID)
            let movieParentID = views.first(where: { $0.collectionType == .movies })?.id
            let showParentID = views.first(where: { $0.collectionType == .tvshows })?.id

            async let fetchedMovies = service.fetchMovies(userID: account.userID, parentID: movieParentID)
            async let fetchedShows = service.fetchShows(userID: account.userID, parentID: showParentID)
            async let fetchedResumeItems = service.fetchResumeItems(userID: account.userID, limit: 24)
            async let fetchedNextUp = try? service.fetchNextUp(userID: account.userID)

            movies = try await fetchedMovies
            shows = try await fetchedShows
            resumeItems = try await fetchedResumeItems
            // Next Up is a nice-to-have; a failure shouldn't block the rest of Home.
            nextUpItems = await fetchedNextUp ?? []
            randomMovies = Array(movies.shuffled().prefix(10))
            loadedAccountID = account.id
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reset() {
        movies = []
        shows = []
        resumeItems = []
        nextUpItems = []
        randomMovies = []
        isLoading = false
        errorMessage = nil
        loadedAccountID = nil
    }

    func refreshResumeItems(using sessionStore: SessionStore) async {
        guard let service = sessionStore.service, let account = sessionStore.activeAccount else {
            return
        }

        do {
            async let nextUp = try? service.fetchNextUp(userID: account.userID)
            let updated = try await service.fetchResumeItems(userID: account.userID, limit: 24)
            let updatedNextUp = await nextUp
            guard sessionStore.activeAccount?.id == account.id else { return }
            resumeItems = updated
            if let updatedNextUp { nextUpItems = updatedNextUp }
        } catch {
            guard sessionStore.activeAccount?.id == account.id else { return }
            errorMessage = error.localizedDescription
        }
    }
}

extension Notification.Name {
    static let resumeStateDidChange = Notification.Name("resumeStateDidChange")
    static let favoriteDidChange = Notification.Name("favoriteDidChange")
    /// userInfo: "itemID" (String) and "isPlayed" (Bool).
    static let playedDidChange = Notification.Name("playedDidChange")
}
