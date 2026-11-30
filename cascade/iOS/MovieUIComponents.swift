//
//  MovieUIComponents.swift
//  cascade
//
//  Created by Thomas Rife on 5/31/26.
//

import AVKit
import SwiftUI
import JellyfinAPI
#if canImport(UIKit)
import UIKit
#endif

enum PosterStyle {
    static let posterAspectRatio: CGFloat = 2 / 3
    static let horizontalPadding: CGFloat = 14
    static let horizontalSpacing: CGFloat = 12
    static let verticalSpacing: CGFloat = 20
    static let cornerRadius: CGFloat = 12

    static func cardWidth(in viewportWidth: CGFloat) -> CGFloat {
        let count = CGFloat(columnCount(in: viewportWidth))
        let spacing = horizontalPadding * 2 + horizontalSpacing * (count - 1)
        return max(0, (viewportWidth - spacing) / count)
    }

    static func gridColumns(in viewportWidth: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: horizontalSpacing),
              count: columnCount(in: viewportWidth))
    }

    private static func columnCount(in viewportWidth: CGFloat) -> Int {
        let availableWidth = viewportWidth - horizontalPadding * 2
        return max(3, Int((availableWidth + horizontalSpacing) / (144 + horizontalSpacing)))
    }
}

struct MovieRailSection: View {
    let title: String
    let movies: [BaseItemDto]
    let service: JellyfinService?
    let emptyText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal, PosterStyle.horizontalPadding)

            HorizontalMovieRail(
                movies: movies,
                service: service,
                emptyText: emptyText
            )
        }
    }
}

struct HorizontalMovieRail: View {
    let movies: [BaseItemDto]
    let service: JellyfinService?
    let emptyText: String

    var body: some View {
        if movies.isEmpty {
            Text(emptyText)
                .foregroundStyle(.secondary)
                .padding(.horizontal, PosterStyle.horizontalPadding)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: PosterStyle.horizontalSpacing) {
                    ForEach(Array(movies.enumerated()), id: \.offset) { _, movie in
                        MoviePosterCard(
                            movie: movie,
                            posterURL: service?.posterURL(for: movie)
                        )
                        .containerRelativeFrame(.horizontal) { width, _ in
                            PosterStyle.cardWidth(in: width)
                        }
                    }
                }
                .padding(.horizontal, PosterStyle.horizontalPadding)
            }
        }
    }
}

struct MoviePosterGridView: View {
    let title: String
    let movies: [BaseItemDto]
    let service: JellyfinService?

    @State private var viewportWidth: CGFloat = 0

    var body: some View {
        ScrollView {
            LazyVGrid(columns: PosterStyle.gridColumns(in: viewportWidth), spacing: PosterStyle.verticalSpacing) {
                ForEach(Array(movies.enumerated()), id: \.offset) { _, movie in
                    MoviePosterCard(
                        movie: movie,
                        posterURL: service?.posterURL(for: movie)
                    )
                }
            }
            .padding(.horizontal, PosterStyle.horizontalPadding)
            .padding(.vertical)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(title)
    }
}

struct MoviePosterCard: View {
    let movie: BaseItemDto
    let posterURL: URL?

    var body: some View {
        NavigationLink {
            MovieDetailView(
                movie: movie,
                posterURL: posterURL
            )
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                PosterArtworkBox(
                    title: movie.name ?? "Untitled",
                    systemImageName: "film",
                    posterURL: posterURL
                )
                .frame(maxWidth: .infinity)

                if posterURL == nil {
                    Text(movie.name ?? "Untitled")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if let year = movie.productionYear {
                    Text(String(year))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PosterArtworkBox: View {
    let title: String
    let systemImageName: String
    let posterURL: URL?

    var body: some View {
        RoundedRectangle(cornerRadius: PosterStyle.cornerRadius, style: .continuous)
            .fill(Color.secondary.opacity(0.12))
            .aspectRatio(PosterStyle.posterAspectRatio, contentMode: .fit)
            .overlay {
                content
                    .clipShape(RoundedRectangle(cornerRadius: PosterStyle.cornerRadius, style: .continuous))
            }
            .clipShape(RoundedRectangle(cornerRadius: PosterStyle.cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: PosterStyle.cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        if let posterURL {
            CachedAsyncImage(url: posterURL) { phase in
                switch phase {
                case let .success(image):
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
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

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: PosterStyle.cornerRadius, style: .continuous)
            .fill(Color.secondary.opacity(0.18))
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: systemImageName)
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)

                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .padding(.horizontal, 12)
                }
            }
    }
}

struct MovieDetailView: View {
    let movie: BaseItemDto
    let posterURL: URL?

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var player: AVPlayer?
    @State private var playbackReporter: PlaybackSessionReporter?
    @State private var isPresentingPlayer = false
    @State private var isPreparingPlayback = false
    @State private var playbackError: String?
    @State private var isExpanded: Bool = false
    @State private var isPresentingMediaInfo = false
    @State private var viewportWidth: CGFloat = 0
    @StateObject private var playbackOptions = MoviePlaybackOptions()

    private let topBleedHeight: CGFloat = 220
    private var usesWideLayout: Bool { viewportWidth >= 620 }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                ScrollView {
                    if usesWideLayout {
                        wideDetailContent
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            posterContainer
                            movieDetails
                                .padding(.horizontal)
                        }
                        .padding(.bottom)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    viewportWidth = width
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(usesWideLayout ? .automatic : .hidden, for: .navigationBar)
            .toolbarColorScheme(usesWideLayout ? nil : .dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isPresentingMediaInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.headline)
                    }
                    .accessibilityLabel("File Info")
                    .accessibilityIdentifier("movie.fileInfo")
                }
            }
        }
        .ignoresSafeArea(edges: usesWideLayout ? [] : .top)
        .fullScreenCover(isPresented: $isPresentingPlayer, onDismiss: stopPlayback) {
            if let player {
                NativeVideoPlayerView(player: player)
                    .ignoresSafeArea()
            }
        }
        .sheet(isPresented: $isPresentingMediaInfo) {
            MovieMediaInfoSheet(
                rows: fileInfo.rows,
                isLoading: playbackOptions.isLoading,
                errorMessage: playbackOptions.errorMessage,
                retry: reloadMediaDetails
            )
        }
        .task(id: movie.id) {
            await loadMediaDetails()
        }
    }

    private var wideDetailContent: some View {
        HStack(alignment: .top, spacing: 28) {
            Rectangle()
                .fill(Color.secondary.opacity(0.12))
                .aspectRatio(PosterStyle.posterAspectRatio, contentMode: .fit)
                .overlay { poster }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .frame(width: min(viewportWidth * 0.34, 340))
                .accessibilityIdentifier("movie.widePoster")

            movieDetails
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(24)
        .frame(maxWidth: 1200)
        .frame(maxWidth: .infinity)
    }

    private var movieDetails: some View {
        VStack(alignment: .leading, spacing: 20) {
            heroDetailsSection
            aboutSection
            informationSection
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("About")
                    .font(.title3)
                    .bold()

                Spacer()

                Button(action: {
                    isExpanded.toggle()
                }) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
            }

            if let overview = movie.overview, !overview.isEmpty {
                Text(overview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(isExpanded ? nil : 2)
            } else {
                Text("No description available.")
                    .foregroundStyle(.secondary)
            }

            if let playbackError {
                Text(playbackError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var informationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Information")
                .font(.title3)
                .bold()

            if let genres = movie.genres, !genres.isEmpty {
                InfoRow(label: "Genres", value: genres.joined(separator: ", "))
            }

            if let genreItems = movie.genreItems, !genreItems.isEmpty {
                InfoRow(label: "Genre Items", value: genreItems.compactMap(\.name).joined(separator: ", "))
            }

            if let studios = movie.studios, !studios.isEmpty {
                InfoRow(label: "Studios", value: studios.compactMap(\.name).joined(separator: ", "))
            }

            if let taglines = movie.taglines, !taglines.isEmpty {
                InfoRow(label: "Taglines", value: taglines.joined(separator: " • "))
            }

            if let officialRating = movie.officialRating, !officialRating.isEmpty {
                InfoRow(label: "Official Rating", value: officialRating)
            }

            if let communityRating = movie.communityRating {
                InfoRow(label: "Audience Rating", value: String(format: "%.1f", communityRating))
            }

            if let criticRating = movie.criticRating {
                InfoRow(label: "Critic Rating", value: String(format: "%.1f", criticRating))
            }

            if let productionYear = movie.productionYear {
                InfoRow(label: "Release Year", value: String(productionYear))
            }

            if let premiereDate = movie.premiereDate {
                InfoRow(label: "Premiere Date", value: premiereDate.formatted(date: .abbreviated, time: .omitted))
            }
        }
        .cardSurface()
    }

    private var posterContainer: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.12))
            .frame(maxWidth: .infinity)
            .aspectRatio(PosterStyle.posterAspectRatio, contentMode: .fit)
            .background(alignment: .top) {
                topBleedBackground
                    .offset(y: -topBleedHeight)
            }
            .overlay {
                poster
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [
                        .black.opacity(0.55),
                        .black.opacity(0.18),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 160)
                .allowsHitTesting(false)
            }
    }

    private var heroDetailsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(movie.name ?? "Untitled")
                .font(.title.weight(.bold))
                .lineLimit(2)

            HStack(alignment: .top, spacing: 12) {
                HStack(spacing: 12) {
                    if let year = movie.productionYear {
                        Text(String(year))
                    }

//                    if let rating = movie.officialRating, !rating.isEmpty {
//                        Text(rating)
//                    }

                    if let runtime = runtimeText {
                        Text(runtime)
                    }
                }

//                Spacer(minLength: 12)

                if let summary = fileInfo.summary {
                    Text(summary)
                        .font(.caption)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

//            if let genres = movie.genres, !genres.isEmpty {
//                Text(genres.joined(separator: " • "))
//                    .font(.footnote.weight(.medium))
//                    .foregroundStyle(.secondary)
//                    .lineLimit(2)
//            }

            Button {
                Task {
                    await startPlayback()
                }
            } label: {
                HStack(spacing: 10) {
                    if isPreparingPlayback {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.headline)
                    }

                    Text(isPreparingPlayback ? "Loading..." : "Play")
                        .font(.headline.weight(.semibold))
                }
                .playButton()
            }
            .buttonStyle(.plain)
            .disabled(isPreparingPlayback)
            .padding(.top, 6)

            playbackControls
        }
    }

    private var playbackControls: some View {
        let versions = playbackOptions.versions
        let currentVersion = versions.first { $0.id == playbackOptions.selection.mediaSourceID }
            ?? versions.first

        return HStack(spacing: 10) {
            MovieTrackSelector(options: playbackOptions, retry: reloadMediaDetails)
                .accessibilityIdentifier("movie.trackSelector")

            if versions.count > 1 {
                Menu {
                    ForEach(versions) { version in
                        Button {
                            playbackOptions.selectVersion(version)
                        } label: {
                            if version.id == currentVersion?.id {
                                Label(version.title, systemImage: "checkmark")
                            } else {
                                Text(version.title)
                            }
                        }
                    }
                } label: {
                    MoviePlaybackPill(title: currentVersion?.title ?? "Version", systemImage: "square.stack")
                }
                .accessibilityLabel("Movie Version")
                .accessibilityValue(currentVersion?.title ?? "")
                .accessibilityIdentifier("movie.versionSelector")
            }
        }
        .buttonStyle(.plain)
        .tint(.primary)
        .disabled(isPreparingPlayback)
    }

    private var topBleedBackground: some View {
        poster
            .frame(maxWidth: .infinity)
            .frame(height: topBleedHeight)
            .blur(radius: 22)
            .clipped()
            .overlay {
                LinearGradient(
                    colors: [
                        .black.opacity(0.45),
                        .black.opacity(0.22),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var poster: some View {
        if let detailPosterURL {
            CachedAsyncImage(url: detailPosterURL) { phase in
                switch phase {
                case let .success(image):
                    GeometryReader { proxy in
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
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

    private var detailPosterURL: URL? {
        sessionStore.service?.posterURL(for: movie, maxHeight: 1600) ?? posterURL
    }

    private var placeholder: some View {
        Color.secondary.opacity(0.18)
            .overlay {
                Image(systemName: "film")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
            }
    }
    
    private struct InfoRow: View {
        let label: String
        let value: String

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.primary)
                
                Text(value)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var runtimeText: String? {
        guard let ticks = playbackOptions.mediaSource?.runTimeTicks ?? movie.runTimeTicks, ticks > 0 else { return nil }
        let totalSeconds = ticks / 10_000_000
        let totalMinutes = totalSeconds / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    private var fileInfo: MovieFileInfo {
        playbackOptions.fileInfo(for: movie)
    }

    private func reloadMediaDetails() {
        Task { await loadMediaDetails() }
    }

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
                quality: settingsStore.playbackQuality,
                trackSelection: playbackOptions.selection,
                prefetchedDetails: playbackOptions.prefetchedDetails(for: service, userID: account.userID)
            )

            let player = try await playbackSession.makePlayer()
            if let startTimeTicks = playbackSession.startTimeTicks, startTimeTicks > 0 {
                await seek(player: player, to: startTimeTicks)
            }
            #if os(iOS)
            AppOrientation.lock(.allButUpsideDown)
            #endif
            self.player = player
            playbackReporter = PlaybackSessionReporter(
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
        playbackReporter?.stop()
        playbackReporter = nil
        player?.pause()
        player = nil
        #if os(iOS)
        AppOrientation.lock(.portrait)
        #endif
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

private struct NativeVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.exitsFullScreenWhenPlaybackEnds = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
    }
}

private struct MovieMediaInfoSheet: View {
    let rows: [(label: String, value: String)]
    let isLoading: Bool
    let errorMessage: String?
    let retry: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isLoading {
                        ProgressView("Loading file details…")
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                        Button("Try Again", action: retry)
                    }
                    if rows.isEmpty && !isLoading && errorMessage == nil {
                        Text("No file details available.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.label)
                                    .font(.caption)
                                    .foregroundStyle(.primary)

                                Text(row.value)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("File Info")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
