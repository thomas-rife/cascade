//
//  TVShowDetailView.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import AVKit
import SwiftUI
import JellyfinAPI

struct TVShowDetailView: View {
    let show: BaseItemDto
    let posterURL: URL?

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var player: AVPlayer?
    @State private var isPresentingPlayer = false
    @State private var isPreparingPlayback = false
    @State private var playbackError: String?

    @StateObject private var playbackOptions = ShowPlaybackOptions()
    @StateObject private var autoplayCoordinator = EpisodeAutoplayCoordinator()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top, spacing: 40) {
                    poster

                    VStack(alignment: .leading, spacing: 20) {
                        Text(show.name ?? "Untitled")
                            .font(.system(size: 42, weight: .bold))

                        if let year = show.productionYear {
                            Text(String(year))
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 24) {
                            if playbackOptions.canPlay || playbackOptions.isLoadingButton {
                                Button {
                                    Task { await startPlayback(playbackOptions.resolvedEpisode, startsFromBeginning: playbackOptions.startsFromBeginning) }
                                } label: {
                                    Group {
                                        if isPreparingPlayback || playbackOptions.isLoadingButton {
                                            ProgressView()
                                        } else {
                                            Label(playbackOptions.buttonLabel,
                                                  systemImage: playbackOptions.startsFromBeginning ? "arrow.counterclockwise" : "play.fill")
                                        }
                                    }
                                    .tvActionLabel()
                                }
                                .disabled(!playbackOptions.canPlay || isPreparingPlayback)
                            }

                            FavoriteButton(item: show, compact: true)

                            Menu {
                                QualityOverrideMenu(override: $playbackOptions.qualityOverride)
                                Divider()
                                Button(
                                    playbackOptions.isPlayed(show) ? "Mark Show as Unwatched" : "Mark Show as Watched",
                                    systemImage: playbackOptions.isPlayed(show) ? "eye.slash" : "checkmark.circle"
                                ) {
                                    Task { await playbackOptions.toggleWatched(show) }
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .tvActionLabel()
                            }
                            .accessibilityLabel("Playback Options")
                        }

                        if let playbackError = playbackError {
                            Text(playbackError).foregroundStyle(.red)
                        }

                        if let overview = show.overview, !overview.isEmpty {
                            Text(overview)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineSpacing(6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if playbackOptions.isLoadingEpisodes {
                    ProgressView("Loading Episodes...")
                        .padding(.top, 20)
                } else {
                    VStack(alignment: .leading, spacing: 32) {
                        ForEach(Array(playbackOptions.seasons.enumerated()), id: \.offset) { _, season in
                            if let seasonID = season.id, let episodes = playbackOptions.episodesBySeasonID[seasonID], !episodes.isEmpty {
                                TVEpisodeRailSection(
                                    title: season.name ?? "Season",
                                    episodes: episodes,
                                    play: { episode in Task { await startPlayback(episode) } },
                                    configureTracks: playbackOptions.openEpisodeTracks,
                                    isPlayed: playbackOptions.isPlayed,
                                    toggleWatched: { episode in Task { await playbackOptions.toggleWatched(episode) } }
                                )
                            }
                        }
                    }
                }

                if let episodeError = playbackOptions.episodeError {
                    Text(episodeError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                let credits = CastCrew(item: playbackOptions.details ?? show)
                CastCrewSectionView(credits: credits, service: sessionStore.service)
                MediaInformationView(item: show, details: playbackOptions.details, yearLabel: "Production Year")
            }
            .padding(60)
        }
//        .navigationTitle(show.name ?? "Show")
        .onChange(of: sessionStore.activeAccount?.id) { _, _ in
            playbackOptions.episodeTrackRequest = nil
            isPresentingPlayer = false
        }
        .onChange(of: autoplayCoordinator.transitionFailure?.localizedDescription) { _, message in
            guard let message else { return }
            playbackError = message
            isPresentingPlayer = false
        }
        .sheet(item: $playbackOptions.episodeTrackRequest) { request in
            EpisodeTrackSheet(options: request.options, title: request.title, itemID: request.id)
        }
        .fullScreenCover(isPresented: $isPresentingPlayer, onDismiss: stopPlayback) {
            if let player {
                TVEpisodePlayerView(player: player, coordinator: autoplayCoordinator)
                    .ignoresSafeArea()
            }
        }
        .task(id: [show.id, sessionStore.activeAccount?.id]) {
            let service = sessionStore.service
            let userID = sessionStore.activeAccount?.userID
            async let details: Void = playbackOptions.loadDetails(itemID: show.id, service: service, userID: userID)
            await playbackOptions.load(show: show, service: service, userID: userID)
            await details
        }
    }

    @ViewBuilder
    private var poster: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.secondary.opacity(0.12))

            if let posterURL {
                CachedAsyncImage(url: posterURL) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        ZStack {
                            placeholder
                            ProgressView()
                        }
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 360, height: 540)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.secondary.opacity(0.18))
            .overlay {
                Image(systemName: "tv")
                    .font(.system(size: 54))
                    .foregroundStyle(.secondary)
            }
    }

    @MainActor
    private func startPlayback(_ selected: BaseItemDto?, startsFromBeginning: Bool = false) async {
        guard let episode = selected, !isPreparingPlayback, !isPresentingPlayer else { return }
        guard let service = sessionStore.service, let account = sessionStore.activeAccount else {
            playbackError = "Missing active session."
            return
        }

        isPreparingPlayback = true
        playbackError = nil
        defer { isPreparingPlayback = false }

        do {
            let quality = playbackOptions.qualityOverride ?? settingsStore.playbackQuality
            let prepared = try await service.preparePlayer(
                episode: episode, userID: account.userID, startsFromBeginning: startsFromBeginning,
                quality: quality, trackOptions: playbackOptions.trackOptions(for: episode)
            )
            guard sessionStore.activeAccount?.id == account.id else { return }
            autoplayCoordinator.startEpisode(
                episode, prepared: prepared, service: service, userID: account.userID,
                quality: quality, episodes: playbackOptions.episodes,
                trackOptions: playbackOptions.trackOptions,
                nextEpisodeTiming: settingsStore.nextEpisodeTiming,
                makeReporter: TVPlaybackSessionReporter.init
            )
            player = prepared.player
            isPresentingPlayer = true
            prepared.player.play()
        } catch {
            playbackError = error.localizedDescription
        }
    }

    @MainActor
    private func stopPlayback() {
        let reporter = autoplayCoordinator.currentReporter
        autoplayCoordinator.cancel()
        player?.pause()
        player = nil

        Task {
            _ = await reporter?.stopAndWait(isFailed: false)
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
            await playbackOptions.refresh()
        }
    }
}

private struct TVEpisodeRailSection: View {
    let title: String
    let episodes: [BaseItemDto]
    let play: (BaseItemDto) -> Void
    let configureTracks: (BaseItemDto) -> Void
    let isPlayed: (BaseItemDto) -> Bool
    let toggleWatched: (BaseItemDto) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.weight(.semibold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: TVCardLayout.spacing) {
                    ForEach(Array(episodes.enumerated()), id: \.offset) { _, episode in
                        TVEpisodeCard(
                            episode: episode,
                            play: { play(episode) },
                            configureTracks: { configureTracks(episode) },
                            isPlayed: isPlayed(episode),
                            toggleWatched: { toggleWatched(episode) }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
            }
        }
    }
}

private struct TVEpisodeCard: View {
    let episode: BaseItemDto
    let play: () -> Void
    let configureTracks: () -> Void
    let isPlayed: Bool
    let toggleWatched: () -> Void

    @EnvironmentObject private var sessionStore: SessionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: play) {
                artwork
            }
            .buttonStyle(.card)
            .accessibilityLabel(episodeTitle)

            HStack(alignment: .top, spacing: 12) {
                Text(episodeTitle)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                Spacer(minLength: 0)
                if isPlayed {
                    Image(systemName: "checkmark")
                        .font(.callout.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                        .accessibilityLabel("Watched")
                }
                if episode.id != nil {
                    EpisodeTrackMenu(title: episodeTitle, action: configureTracks, isPlayed: isPlayed, toggleWatched: toggleWatched)
                }
            }
        }
        .frame(width: 360, alignment: .leading)

    }

    private var episodeTitle: String {
        if let index = episode.indexNumber {
            return "E\(index) • \(episode.name ?? "Untitled")"
        }
        return episode.name ?? "Untitled"
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.secondary.opacity(0.12))

            if let thumbURL = sessionStore.service?.thumbURL(for: episode, maxHeight: 320) {
                CachedAsyncImage(url: thumbURL) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        ZStack {
                            placeholder
                            ProgressView()
                        }
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 360, height: 202)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.secondary.opacity(0.18))
            .overlay {
                Image(systemName: "tv")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
            }
    }

}
