//
//  ShowPlaybackOptions.swift
//  cascade
//
//  Shared show-detail playback logic: episode resolution and player preparation.
//

import AVFoundation
import Combine
import Foundation
import JellyfinAPI

/// A player and its playback session, ready to be presented by the view.
struct PreparedPlayer {
    let player: AVPlayer
    let session: PreparedPlaybackSession
}

/// Shared state for the primary playback button on show detail pages.
///
/// Resolves the episode the button should target (never watched, partially
/// watched, completed episode, or completed series) and prepares the player
/// through the existing Jellyfin playback pipeline.
@MainActor
final class ShowPlaybackOptions: ObservableObject {
    @Published private(set) var seasons: [BaseItemDto] = []
    @Published private(set) var episodesBySeasonID: [String: [BaseItemDto]] = [:]
    @Published private(set) var isLoadingEpisodes = false
    @Published private(set) var episodeError: String?
    @Published private(set) var isLoadingButton = true
    @Published private(set) var selection: SeriesPlaybackSelection?
    @Published private(set) var details: BaseItemDto?

    @Published var episodeTrackRequest: EpisodeTrackRequest?
    /// Watched changes made on this page, until a refresh brings the server's state.
    @Published private(set) var playedOverrides: [String: Bool] = [:]

    /// Quality for plays started from this page, including autoplay; nil follows Settings.
    @Published var qualityOverride: PlaybackQualityPreset?

    private(set) var episodes: [BaseItemDto] = []
    private var trackOptionsByEpisodeID: [String: MoviePlaybackOptions] = [:]
    private var showID: String?
    private var service: JellyfinService?
    private var userID: String?
    private var generation = 0
    private var refreshGeneration = 0

    var buttonLabel: String { selection?.label ?? "Play" }
    var resolvedEpisode: BaseItemDto? { selection?.episode }
    var startsFromBeginning: Bool { selection?.startsFromBeginning ?? false }
    var canPlay: Bool { selection != nil && !isLoadingButton }

    func openEpisodeTracks(for episode: BaseItemDto) {
        guard let id = episode.id else { return }
        let options = trackOptionsByEpisodeID[id] ?? MoviePlaybackOptions()
        trackOptionsByEpisodeID[id] = options
        episodeTrackRequest = EpisodeTrackRequest(id: id, title: episode.name ?? "Episode", options: options)
    }

    func trackOptions(for episode: BaseItemDto) -> MoviePlaybackOptions? {
        episode.id.flatMap { trackOptionsByEpisodeID[$0] }
    }

    func loadDetails(itemID: String?, service: JellyfinService?, userID: String?) async {
        details = nil
        guard let itemID, let service, let userID else { return }
        guard let item = try? await service.fetchMediaDetails(itemID: itemID, userID: userID),
              !Task.isCancelled else { return }
        details = item
    }

    func load(show: BaseItemDto, service: JellyfinService?, userID: String?) async {
        generation += 1
        let requestGeneration = generation
        if showID != show.id || self.service !== service || self.userID != userID {
            episodeTrackRequest = nil
            trackOptionsByEpisodeID.removeAll()
        }
        self.showID = show.id
        self.service = service
        self.userID = userID

        seasons = []
        episodesBySeasonID = [:]
        episodes = []
        selection = nil
        episodeError = nil
        isLoadingEpisodes = true
        isLoadingButton = true
        defer {
            if generation == requestGeneration {
                isLoadingEpisodes = false
                isLoadingButton = false
            }
        }

        guard let showID, let service, let userID else {
            episodeError = "Missing active session."
            return
        }

        async let seasonRequest = service.fetchSeasons(userID: userID, seriesID: showID)
        do {
            let loadedEpisodes = try await service.fetchAllEpisodes(userID: userID, seriesID: showID, includeRailDetails: true)
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            episodes = loadedEpisodes
            selection = SeriesPlaybackSelection.resolve(episodes: loadedEpisodes)
            isLoadingButton = false

            let loadedSeasons = try await seasonRequest
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            seasons = loadedSeasons
            updateRails()
        } catch {
            guard generation == requestGeneration, !Task.isCancelled else { return }
            episodeError = error.localizedDescription
        }
    }

    func isPlayed(_ item: BaseItemDto) -> Bool {
        item.id.flatMap { playedOverrides[$0] } ?? (item.userData?.isPlayed == true)
    }

    /// Marks an episode, or the whole show, as watched or unwatched, then refreshes
    /// the rails and the Play button so they reflect it.
    func toggleWatched(_ item: BaseItemDto) async {
        guard let itemID = item.id, let service, let userID else { return }
        do {
            let isPlayed = try await service.setPlayed(itemID: itemID, userID: userID, isPlayed: !isPlayed(item))
            playedOverrides[itemID] = isPlayed
            NotificationCenter.default.post(
                name: .playedDidChange, object: nil,
                userInfo: ["itemID": itemID, "isPlayed": isPlayed]
            )
            await refresh()
            // Refreshed episodes carry their own state now. Only the show's own flag isn't reloaded.
            playedOverrides = playedOverrides.filter { $0.key == showID }
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
        } catch {
            episodeError = error.localizedDescription
        }
    }

    /// Refresh progress with one bulk episode request and keep the current rails and button visible.
    func refresh() async {
        guard let showID, let service, let userID else { return }
        let requestGeneration = generation
        refreshGeneration += 1
        let refresh = refreshGeneration
        do {
            let loadedEpisodes = try await service.fetchAllEpisodes(userID: userID, seriesID: showID, includeRailDetails: true)
            try Task.checkCancellation()
            guard generation == requestGeneration, refreshGeneration == refresh else { return }
            episodes = loadedEpisodes
            selection = SeriesPlaybackSelection.resolve(episodes: loadedEpisodes)
            updateRails()
        } catch {
            guard generation == requestGeneration, refreshGeneration == refresh, !Task.isCancelled else { return }
            episodeError = error.localizedDescription
        }
    }

    private func updateRails() {
        let bySeasonID = Dictionary(grouping: episodes, by: \.seasonID)
        let byNumber = Dictionary(grouping: episodes.filter { $0.seasonID == nil }, by: \.parentIndexNumber)
        var rails: [String: [BaseItemDto]] = [:]
        for season in seasons {
            guard let id = season.id else { continue }
            rails[id] = ((bySeasonID[id] ?? []) + (byNumber[season.indexNumber] ?? []))
                .sorted { ($0.indexNumber ?? Int.max) < ($1.indexNumber ?? Int.max) }
        }
        episodesBySeasonID = rails
        episodeError = selection == nil ? "No playable episodes found." : nil
    }
}

extension JellyfinService {
    func preparePlayer(
        episode: BaseItemDto,
        userID: String,
        startsFromBeginning: Bool = false,
        quality: PlaybackQualityPreset,
        trackOptions: MoviePlaybackOptions? = nil
    ) async throws -> PreparedPlayer {
        let session = try await prepareEpisodeSession(
            episode: episode, userID: userID, quality: quality,
            startTimeTicks: startsFromBeginning ? 0 : nil, trackOptions: trackOptions
        )
        let player = AVPlayer(url: session.streamURL)
        if let ticks = session.startTimeTicks, ticks > 0 {
            let time = CMTime(value: Int64(ticks), timescale: 10_000_000)
            await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        try Task.checkCancellation()
        return PreparedPlayer(player: player, session: session)
    }

    fileprivate func prepareEpisodeSession(
        episode: BaseItemDto,
        userID: String,
        quality: PlaybackQualityPreset,
        startTimeTicks: Int?,
        trackOptions: MoviePlaybackOptions?
    ) async throws -> PreparedPlaybackSession {
        let details = trackOptions?.prefetchedDetails(for: self, userID: userID)
        let episodeDetails = details.flatMap { $0.id == episode.id ? $0 : nil }
        return try await preparePlaybackSession(
            for: episode, userID: userID, quality: quality, startTimeTicks: startTimeTicks,
            trackSelection: episodeDetails == nil ? .init() : (trackOptions?.selection ?? .init()),
            prefetchedDetails: episodeDetails
        )
    }

}

extension EpisodeAutoplayCoordinator {
    func startEpisode(
        _ episode: BaseItemDto,
        prepared: PreparedPlayer,
        service: JellyfinService,
        userID: String,
        quality: PlaybackQualityPreset,
        episodes: [BaseItemDto]? = nil,
        trackOptions: ((BaseItemDto) -> MoviePlaybackOptions?)? = nil,
        nextEpisodeTiming: NextEpisodeTiming,
        makeReporter: @escaping (AVPlayer, JellyfinService, PreparedPlaybackSession) -> AutoplayControllableReporting
    ) {
        // Continue Watching has no episode rails to reuse. Load its series
        // once and share the result across every handoff in this player.
        var successors: [String: BaseItemDto]?
        start(
            player: prepared.player,
            reporter: makeReporter(prepared.player, service, prepared.session),
            episode: episode,
            resolveNext: { episode in
                guard let seriesID = episode.seriesID,
                      let id = SequentialEpisodeResolver.identifier(of: episode) else { return nil }
                if successors == nil {
                    let catalog: [BaseItemDto]
                    if let episodes {
                        catalog = episodes
                    } else {
                        catalog = try await service.fetchAllEpisodes(userID: userID, seriesID: seriesID)
                    }
                    successors = SequentialEpisodeResolver.successors(in: catalog, seriesID: seriesID)
                }
                return successors?[id]
            },
            prepareNext: { episode in
                let session = try await service.prepareEpisodeSession(
                    episode: episode, userID: userID, quality: quality,
                    startTimeTicks: 0, trackOptions: trackOptions?(episode)
                )
                return .init(item: AVPlayerItem(url: session.streamURL)) { player in
                    makeReporter(player, service, session)
                }
            },
            resolveMarkers: { episode in
                guard let id = episode.id else { return PlaybackMarkers() }
                var markers = await service.fetchPlaybackMarkers(itemID: id, userID: userID)
                // "After Credits End" still skips intros; it only ignores the credits marker.
                if nextEpisodeTiming == .end { markers.creditsStart = nil }
                return markers
            }
        )
    }
}
