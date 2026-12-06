//
//  TVMovieDetailView.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import AVKit
import SwiftUI
import JellyfinAPI

struct TVMovieDetailView: View {
    let movie: BaseItemDto
    let posterURL: URL?

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var player: AVPlayer?
    @State private var playbackReporter: TVPlaybackSessionReporter?
    @State private var isPresentingPlayer = false
    @State private var isPreparingPlayback = false
    @State private var playbackError: String?
    @State private var isSynopsisExpanded = false
    @State private var isSynopsisTruncated = false
    @State private var isFileInfoExpanded = false
    @State private var playedOverride: Bool?
    @StateObject private var playbackOptions = MoviePlaybackOptions()

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 52) {
                poster
                movieSummary
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 64)
        }
        .fullScreenCover(isPresented: $isPresentingPlayer, onDismiss: stopPlayback) {
            if let player {
                TVVideoPlayerView(player: player)
                    .ignoresSafeArea()
            }
        }
        .task(id: movie.id) {
            await loadMediaDetails()
        }
    }

    private var metaLine: String? {
        var values: [String] = []
        if let year = movie.productionYear {
            values.append(String(year))
        }
        if let rating = movie.officialRating, !rating.isEmpty {
            values.append(rating)
        }
        if let runtimeText {
            values.append(runtimeText)
        }
        return values.isEmpty ? nil : values.joined(separator: " • ")
    }

    private var runtimeText: String? {
        guard let runTimeTicks = movie.runTimeTicks, runTimeTicks > 0 else { return nil }
        let totalMinutes = runTimeTicks / 10_000_000 / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }
    
    private var isPlayed: Bool {
        playedOverride ?? (movie.userData?.isPlayed == true)
    }

    @MainActor
    private func toggleWatched() async {
        guard let itemID = movie.id, let service = sessionStore.service, let account = sessionStore.activeAccount else { return }
        do {
            let isPlayed = try await service.setPlayed(itemID: itemID, userID: account.userID, isPlayed: !isPlayed)
            playedOverride = isPlayed
            NotificationCenter.default.post(
                name: .playedDidChange, object: nil,
                userInfo: ["itemID": itemID, "isPlayed": isPlayed]
            )
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
        } catch {
            playbackError = error.localizedDescription
        }
    }

    private var movieSummary: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text(movie.name ?? "Untitled")
                    .font(.largeTitle.bold())

                ForEach([metaLine, fileInfo.summary].compactMap { $0 }, id: \.self) { line in
                    Text(line)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 24) {
                Button {
                    Task { await startPlayback() }
                } label: {
                    Group {
                        if isPreparingPlayback {
                            ProgressView()
                        } else {
                            Label((movie.userData?.playbackPositionTicks ?? 0) > 0 ? "Resume" : "Play",
                                  systemImage: "play.fill")
                        }
                    }
                    .tvActionLabel()
                }
                .disabled(isPreparingPlayback)

                FavoriteButton(item: movie, compact: true)

                // File Info stays an expandable section below on Apple TV.
                MovieOptionsMenu(
                    options: playbackOptions,
                    retry: { Task { await loadMediaDetails() } },
                    isPlayed: isPlayed,
                    toggleWatched: { Task { await toggleWatched() } }
                ) {
                    Image(systemName: "ellipsis")
                        .tvActionLabel()
                }
            }

            if let playbackError {
                Text(playbackError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if let overview = playbackOptions.details?.overview ?? movie.overview, !overview.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MeasuredOverview(
                        text: overview, isExpanded: isSynopsisExpanded, lineSpacing: 5,
                        isTruncated: $isSynopsisTruncated
                    )

                    if isSynopsisTruncated {
                        Button {
                            isSynopsisExpanded.toggle()
                        } label: {
                            Label(isSynopsisExpanded ? "Show Less" : "Read More",
                                  systemImage: isSynopsisExpanded ? "chevron.up" : "chevron.down")
                                .tvActionLabel()
                        }
                        .font(.callout)
                    }
                }
            }

            technicalDetails

            let credits = CastCrew(people: playbackOptions.details?.people ?? movie.people)
            CastCrewSectionView(credits: credits, service: sessionStore.service)
            MediaInformationView(item: movie, details: playbackOptions.details, yearLabel: "Release Year")
            RelatedMoviesSection(movie: movie, genre: (playbackOptions.details?.genres ?? movie.genres)?.first) { related in
                NavigationLink {
                    TVMovieDetailView(
                        movie: related,
                        posterURL: sessionStore.service?.posterURL(for: related, maxHeight: 1200)
                    )
                } label: {
                    TVPosterCard(
                        posterURL: sessionStore.service?.posterURL(for: related, maxHeight: 600),
                        systemImage: "film"
                    )
                }
                .buttonStyle(.card)
                .accessibilityLabel(related.name ?? "Untitled")
            }
        }
    }

    private var fileInfo: MovieFileInfo {
        playbackOptions.fileInfo(for: movie)
    }

    private var technicalDetails: some View {
        let info = fileInfo

        return VStack(alignment: .leading, spacing: 20) {
            Button {
                isFileInfoExpanded.toggle()
            } label: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label("File Info", systemImage: "info.circle")
                            .font(.headline)
                        Spacer()
                        Image(systemName: isFileInfoExpanded ? "chevron.up" : "chevron.down")
                            .accessibilityHidden(true)
                    }

                    if !info.glanceRows.isEmpty {
                        HStack(alignment: .top, spacing: 32) {
                            ForEach(info.glanceRows, id: \.label) { row in
                                infoRow(row.label, value: row.value)
                            }
                        }
                    }
                }
                .tvActionLabel()
            }
            .accessibilityValue(isFileInfoExpanded ? "Expanded" : "Collapsed")

            if isFileInfoExpanded {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(info.rows, id: \.label) { row in
                        infoRow(row.label, value: row.value)
                    }
                    if let track = info.defaultAudioTrackText {
                        infoRow("Default Audio Track", value: track)
                    }

                    if playbackOptions.isLoading {
                        ProgressView("Loading file details…")
                    } else if let error = playbackOptions.errorMessage {
                        Text(error)
                            .foregroundStyle(.secondary)
                        Button {
                            Task { await loadMediaDetails() }
                        } label: {
                            Text("Try Again").tvActionLabel()
                        }
                    } else if info.rows.isEmpty {
                        Text("No file details available.")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
            }
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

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
                Image(systemName: "film")
                    .font(.system(size: 54))
                    .foregroundStyle(.secondary)
            }
    }

    @MainActor
    private func loadMediaDetails() async {
        await playbackOptions.load(
            itemID: movie.id,
            service: sessionStore.service,
            userID: sessionStore.activeAccount?.userID
        )
    }

    @MainActor
    private func startPlayback() async {
        guard let service = sessionStore.service, let account = sessionStore.activeAccount else {
            playbackError = "Missing active session."
            return
        }

        isPreparingPlayback = true
        playbackError = nil
        defer { isPreparingPlayback = false }

        do {
            let playbackSession = try await service.preparePlaybackSession(
                for: movie,
                userID: account.userID,
                quality: playbackOptions.qualityOverride ?? settingsStore.playbackQuality,
                trackSelection: playbackOptions.selection,
                prefetchedDetails: playbackOptions.prefetchedDetails(for: service, userID: account.userID)
            )
            let player = try await playbackSession.makePlayer()
            if let startTimeTicks = playbackSession.startTimeTicks, startTimeTicks > 0 {
                await seek(player: player, to: startTimeTicks)
            }
            self.player = player
            playbackReporter = TVPlaybackSessionReporter(
                player: player,
                service: service,
                session: playbackSession
            )
            isPresentingPlayer = true
            player.play()
        } catch {
            playbackError = error.localizedDescription
        }
    }

    @MainActor
    private func stopPlayback() {
        let reporter = playbackReporter
        playbackReporter = nil
        player?.pause()
        player = nil

        Task {
            _ = await reporter?.stopAndWait()
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
        }
    }

    private func seek(player: AVPlayer, to ticks: Int) async {
        let time = CMTime(value: Int64(ticks), timescale: 10_000_000)
        await withCheckedContinuation { continuation in
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                continuation.resume()
            }
        }
    }
}
