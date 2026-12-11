//
//  MacHomeView.swift
//  cascade
//
//  Created by Thomas Rife on 12/10/26.
//

import AVKit
import JellyfinAPI
import SwiftUI

struct MacVHomeView: View {
    @ObservedObject var homeStore: HomeStore

    @EnvironmentObject private var sessionStore: SessionStore

    var body: some View {
        NavigationStack {
            Group {
                if homeStore.isLoading && homeStore.movies.isEmpty && homeStore.resumeItems.isEmpty {
                    ProgressView("Loading Library...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage = homeStore.errorMessage,
                          homeStore.movies.isEmpty,
                          homeStore.resumeItems.isEmpty {
                    ContentUnavailableView(
                        "Couldn’t Load Home",
                        systemImage: "wifi.exclamationmark",
                        description: Text(errorMessage)
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 36) {
                            if !homeStore.recentResumeItems.isEmpty {
                                TVLandscapeRailSection(
                                    title: "Continue Watching",
                                    items: homeStore.recentResumeItems,
                                    artwork: { item in
                                        sessionStore.service?.landscapeArtworkURL(for: item, maxWidth: 760, maxHeight: 428)
                                    }
                                )
                            }
                            

                            if !homeStore.visibleNextUpItems.isEmpty {
                                TVLandscapeRailSection(
                                    title: "Next Up",
                                    items: homeStore.visibleNextUpItems,
                                    artwork: { item in
                                        sessionStore.service?.landscapeArtworkURL(for: item, maxWidth: 760, maxHeight: 428)
                                    }
                                )
                            }

                            if !homeStore.recentMovies.isEmpty {
                                TVLandscapeRailSection(
                                    title: "Recently Added",
                                    items: homeStore.recentMovies,
                                    artwork: { item in
                                        sessionStore.service?.landscapeArtworkURL(for: item, maxWidth: 760, maxHeight: 428)
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 40)
                    }
                }
            }
        }
        .task(id: sessionStore.activeAccount?.id) {
            homeStore.reset()
            await homeStore.load(using: sessionStore)
        }
        .onReceive(NotificationCenter.default.publisher(for: .resumeStateDidChange)) { _ in
            Task {
                await homeStore.refreshResumeItems(using: sessionStore)
            }
        }
    }
}

private struct TVLandscapeRailSection: View {
    let title: String
    let items: [BaseItemDto]
    let artwork: (BaseItemDto) -> URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.weight(.semibold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: TVCardLayout.spacing) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        TVLandscapeMediaCard(
                            item: item,
                            artworkURL: artwork(item)
                        )
                    }
                }
                .padding(.vertical, 16)
            }
            .scrollClipDisabled()
        }
    }
}

private struct TVLandscapeMediaCard: View {
    let item: BaseItemDto
    let artworkURL: URL?

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @StateObject private var autoplayCoordinator = EpisodeAutoplayCoordinator()
    @State private var player: AVPlayer?
    @State private var playbackReporter: TVPlaybackSessionReporter?
    @State private var isPresentingPlayer = false
    @State private var isPreparingPlayback = false
    @State private var playbackError: String?

    private var isShowLike: Bool {
        item.type == .series || item.type == .episode
    }

    private var progressFraction: Double? {
        guard
            let playedPercentage = item.userData?.playedPercentage,
            playedPercentage > 0
        else {
            return nil
        }

        return min(max(playedPercentage / 100, 0), 1)
    }

    var body: some View {
        Button {
            Task {
                await startPlayback()
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))

                if let artworkURL {
                    CachedAsyncImage(url: artworkURL) { phase in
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

                if let progressFraction {
                    VStack {
                        Spacer()
                        TVProgressBar(progress: progressFraction)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 16)
                    }
                }
            }
            .frame(width: 520, height: 292)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.card)
        .disabled(isPreparingPlayback)
        .overlay(alignment: .topLeading) {
            if isPreparingPlayback {
                ProgressView()
                    .padding(18)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let playbackError {
                Text(playbackError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 28)
            }
        }
        .onChange(of: sessionStore.activeAccount?.id) { _, _ in
            isPresentingPlayer = false
        }
        .onChange(of: autoplayCoordinator.transitionFailure?.localizedDescription) { _, message in
            guard let message else { return }
            playbackError = message
            isPresentingPlayer = false
        }
        .fullScreenCover(isPresented: $isPresentingPlayer, onDismiss: stopPlayback) {
            if let player {
                Group {
                    if item.type == .episode {
                        TVEpisodePlayerView(player: player, coordinator: autoplayCoordinator)
                    } else {
                        TVVideoPlayerView(player: player)
                    }
                }
                .ignoresSafeArea()
            }
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color.secondary.opacity(0.18))
            .overlay {
                Image(systemName: isShowLike ? "tv" : "film")
                    .font(.system(size: 46))
                    .foregroundStyle(.secondary)
            }
    }

    @MainActor
    private func startPlayback() async {
        guard !isPreparingPlayback, !isPresentingPlayer else { return }
        guard let service = sessionStore.service, let account = sessionStore.activeAccount else {
            playbackError = "Missing active session."
            return
        }

        isPreparingPlayback = true
        playbackError = nil
        defer { isPreparingPlayback = false }

        do {
            let quality = settingsStore.playbackQuality
            let prepared = try await service.preparePlayer(episode: item, userID: account.userID, quality: quality)
            guard sessionStore.activeAccount?.id == account.id else { return }
            if item.type == .episode {
                autoplayCoordinator.startEpisode(
                    item, prepared: prepared, service: service, userID: account.userID,
                    quality: quality, nextEpisodeTiming: settingsStore.nextEpisodeTiming,
                    makeReporter: TVPlaybackSessionReporter.init
                )
            } else {
                playbackReporter = TVPlaybackSessionReporter(player: prepared.player, service: service, session: prepared.session)
            }
            player = prepared.player
            isPresentingPlayer = true
            prepared.player.play()
        } catch {
            playbackError = error.localizedDescription
        }
    }

    @MainActor
    private func stopPlayback() {
        let reporter = autoplayCoordinator.currentReporter ?? playbackReporter
        autoplayCoordinator.cancel()
        playbackReporter = nil
        player?.pause()
        player = nil

        Task {
            _ = await reporter?.stopAndWait(isFailed: false)
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
        }
    }


}

private struct TVProgressBar: View {
    let progress: Double

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.black.opacity(0.35))
                .frame(height: 8)

            GeometryReader { proxy in
                Capsule()
                    .fill(.white)
                    .frame(width: proxy.size.width * progress, height: 8)
            }
        }
        .frame(height: 8)
    }
}

#Preview {
    MacHomeView(homeStore: HomeStore())
        .environmentObject(SessionStore())
        .environmentObject(SettingsStore())
}
