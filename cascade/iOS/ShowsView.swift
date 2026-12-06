//
//  ShowsView.swift
//  cascade
//
//  Created by Thomas Rife on 5/31/26.
//

import AVKit
import SwiftUI
import JellyfinAPI

struct ShowsView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var homeStore: HomeStore

    var body: some View {
        LibraryPosterView(
            title: "Shows",
            emptyMessage: "No shows found.",
            items: homeStore.shows,
            homeStore: homeStore
        ) { show in
            NavigationLink {
                ShowDetailView(
                    show: show,
                    posterURL: sessionStore.service?.posterURL(for: show, maxHeight: 900)
                )
            } label: {
                ShowPosterCard(show: show, posterURL: sessionStore.service?.posterURL(for: show))
            }
            .buttonStyle(.plain)
        }
    }
}

#Preview {
    ShowsView(homeStore: HomeStore())
        .environmentObject(SessionStore())
}

private struct ShowPosterCard: View {
    let show: BaseItemDto
    let posterURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PosterArtworkBox(
                title: show.name ?? "Untitled",
                systemImageName: "tv",
                posterURL: posterURL
            )
            .frame(maxWidth: .infinity)

            if posterURL == nil {
                Text(show.name ?? "Untitled")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            WatchedCaption(text: show.productionYear.map(String.init), isPlayed: show.userData?.isPlayed == true)
        }
        .contentShape(Rectangle())
    }
}

struct ShowDetailView: View {
    let show: BaseItemDto
    let posterURL: URL?

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @StateObject private var playbackOptions = ShowPlaybackOptions()
    @StateObject private var autoplayCoordinator = EpisodeAutoplayCoordinator()


    @State private var player: AVPlayer?
    @State private var isPresentingPlayer = false
    @State private var isPreparingPlayback = false
    @State private var playbackError: String?
    @State private var isExpanded = false

    var body: some View {
        MediaDetailLayout(posterAccessibilityID: "show.widePoster", compactPosterHeight: 620) {
            poster
        } details: {
            showDetails
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                WatchedToolbarButton(isPlayed: playbackOptions.isPlayed(show), label: "Show") {
                    Task { await playbackOptions.toggleWatched(show) }
                }
            }
        }
        .task(id: [show.id, sessionStore.activeAccount?.id]) {
            let service = sessionStore.service
            let userID = sessionStore.activeAccount?.userID
            async let details: Void = playbackOptions.loadDetails(itemID: show.id, service: service, userID: userID)
            await playbackOptions.load(show: show, service: service, userID: userID)
            await details
        }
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
                EpisodePlayerView(player: player, coordinator: autoplayCoordinator)
                    .ignoresSafeArea()
            }
        }
    }

    private var showDetails: some View {
        let credits = CastCrew(item: playbackOptions.details ?? show)
        return LazyVStack(alignment: .leading, spacing: 20) {
            heroDetailsSection
            aboutAndEpisodes
            CastCrewSectionView(credits: credits, service: sessionStore.service)
            MediaInformationView(item: show, details: playbackOptions.details, yearLabel: "Production Year")
        }
    }

    private var aboutAndEpisodes: some View {
        VStack(alignment: .leading, spacing: 14) {
            AboutSection(overview: show.overview, isExpanded: $isExpanded)

            if playbackOptions.isLoadingEpisodes {
                ProgressView("Loading episodes...")
                    .padding(.top)
            } else {
                ForEach(Array(playbackOptions.seasons.enumerated()), id: \.offset) { _, season in
                    if let seasonID = season.id,
                       let episodes = playbackOptions.episodesBySeasonID[seasonID],
                       !episodes.isEmpty {
                        EpisodeRailSection(
                            title: season.name ?? "Season",
                            episodes: episodes,
                            service: sessionStore.service,
                            play: { episode in Task { await startPlayback(episode) } },
                            configureTracks: playbackOptions.openEpisodeTracks,
                            isPlayed: playbackOptions.isPlayed,
                            toggleWatched: { episode in Task { await playbackOptions.toggleWatched(episode) } }
                        )
                    }
                }
            }

            if let episodeError = playbackOptions.episodeError {
                Text(episodeError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var heroDetailsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(show.name ?? "Untitled")
                .font(.title.weight(.bold))
                .lineLimit(2)

            HStack(spacing: 12) {
                if let year = show.productionYear {
                    Text(String(year))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                if playbackOptions.canPlay || playbackOptions.isLoadingButton {
                    Button {
                        Task {
                            await startPlayback(playbackOptions.resolvedEpisode, startsFromBeginning: playbackOptions.startsFromBeginning)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if isPreparingPlayback || playbackOptions.isLoadingButton {
                                ProgressView()
                                    .tint(.black)
                            } else {
                                Image(systemName: playbackOptions.startsFromBeginning ? "arrow.counterclockwise" : "play.fill")
                                    .font(.headline)
                            }

                            Text(isPreparingPlayback || playbackOptions.isLoadingButton ? "Loading..." : playbackOptions.buttonLabel)
                                .font(.headline.weight(.semibold))
                        }
                        .playButton()
                    }
                    .buttonStyle(.plain)
                    .disabled(!playbackOptions.canPlay || isPreparingPlayback)
                } else {
                    Spacer()
                }

                FavoriteButton(item: show, compact: true)

                Menu {
                    QualityOverrideMenu(override: $playbackOptions.qualityOverride)
                } label: {
                    PlaybackCircleLabel(systemImage: "ellipsis")
                }
                .buttonStyle(.plain)
                .tint(.primary)
                .accessibilityLabel("Playback Options")
                .accessibilityIdentifier("show.options")
            }
            .padding(.top, 6)

            if let errorMessage = playbackError {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var poster: some View {
        if let posterURL {
            CachedAsyncImage(url: posterURL) { phase in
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

    private var placeholder: some View {
        Color.secondary.opacity(0.18)
            .overlay {
                Image(systemName: "tv")
                    .font(.system(size: 40))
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
                makeReporter: PlaybackSessionReporter.init
            )

            #if os(iOS)
            AppOrientation.lock(.allButUpsideDown)
            #endif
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
        #if os(iOS)
        AppOrientation.lock(.portrait)
        #endif

        Task {
            _ = await reporter?.stopAndWait(isFailed: false)
            NotificationCenter.default.post(name: .resumeStateDidChange, object: nil)
            await playbackOptions.refresh()
        }
    }
}

private struct EpisodeRailSection: View {
    let title: String
    let episodes: [BaseItemDto]
    let service: JellyfinService?
    let play: (BaseItemDto) -> Void
    let configureTracks: (BaseItemDto) -> Void
    let isPlayed: (BaseItemDto) -> Bool
    let toggleWatched: (BaseItemDto) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(episodes.enumerated()), id: \.offset) { _, episode in
                        EpisodeCard(
                            episode: episode,
                            artworkURL: service?.thumbURL(for: episode),
                            play: { play(episode) },
                            configureTracks: { configureTracks(episode) },
                            isPlayed: isPlayed(episode),
                            toggleWatched: { toggleWatched(episode) }
                        )
                    }
                }
            }
        }
    }
}

private struct EpisodeCard: View {
    let episode: BaseItemDto
    let artworkURL: URL?
    let play: () -> Void
    let configureTracks: () -> Void
    let isPlayed: Bool
    let toggleWatched: () -> Void

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))

                    if let artworkURL {
                        CachedAsyncImage(url: artworkURL) { phase in
                            switch phase {
                            case let .success(image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            case .failure:
                                episodePlaceholder
                            case .empty:
                                ZStack {
                                    episodePlaceholder
                                    ProgressView()
                                }
                            @unknown default:
                                episodePlaceholder
                            }
                        }
                    } else {
                        episodePlaceholder
                    }
                }
                .frame(width: 240, height: 135)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text(episodeTitle)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    // Leaves room for the options button beside the title.
                    .padding(.trailing, 28)

                WatchedCaption(text: episodeDuration, isPlayed: isPlayed)

                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

            }
            .frame(width: 240, alignment: .leading)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            // An overlay keeps the menu out of the play button and out of the card's layout,
            // so the row height doesn't change. It sits level with the title's first line.
            if episode.id != nil {
                EpisodeTrackMenu(title: episodeTitle, action: configureTracks, isPlayed: isPlayed, toggleWatched: toggleWatched)
                    .foregroundStyle(.secondary)
                    .padding(.top, 137)
                    .offset(x: 8)
            }
        }
    }

    private var episodeTitle: String {
        if let index = episode.indexNumber {
            return "E\(index) • \(episode.name ?? "Untitled")"
        }

        return episode.name ?? "Untitled"
    }

    private var episodeDuration: String? {
        guard let runTimeTicks = episode.runTimeTicks, runTimeTicks > 0 else {
            return nil
        }

        let totalSeconds = runTimeTicks / 10_000_000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }

        return "\(minutes)m"
    }

    private var episodePlaceholder: some View {
        Color.secondary.opacity(0.18)
            .overlay {
                Image(systemName: "tv")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
            }
    }

}

struct EpisodePlayerView: View {
    let player: AVPlayer
    @ObservedObject var coordinator: EpisodeAutoplayCoordinator

    var body: some View {
        EpisodeVideoPlayerView(player: player, coordinator: coordinator, exitsOnEnd: coordinator.exitsOnEnd)
    }
}

private struct EpisodeVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let coordinator: EpisodeAutoplayCoordinator
    let exitsOnEnd: Bool

    func makeCoordinator() -> AutoplayOverlayHost {
        AutoplayOverlayHost(coordinator: coordinator)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.delegate = context.coordinator
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.exitsFullScreenWhenPlaybackEnds = exitsOnEnd
        context.coordinator.attach(to: controller.view)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
        controller.exitsFullScreenWhenPlaybackEnds = exitsOnEnd
    }
}

/// AVKit can move playback into its own full-screen presentation, for example
/// when an iPhone rotates to landscape. A SwiftUI layer stacked over the player
/// stays behind that presentation, so the autoplay overlay lives in whichever
/// view AVKit is currently showing.
final class AutoplayOverlayHost: NSObject, AVPlayerViewControllerDelegate {
    private let hosting: UIHostingController<AutoplayOverlayContainer>
    private var constraints: [NSLayoutConstraint] = []

    init(coordinator: EpisodeAutoplayCoordinator) {
        hosting = UIHostingController(rootView: AutoplayOverlayContainer(coordinator: coordinator))
        hosting.sizingOptions = .intrinsicContentSize
        hosting.view.backgroundColor = .clear
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        super.init()
    }

    func attach(to container: UIView) {
        NSLayoutConstraint.deactivate(constraints)
        hosting.view.removeFromSuperview()
        container.addSubview(hosting.view)
        // Sized to its content so the player controls stay tappable everywhere else.
        constraints = [
            hosting.view.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor, constant: -18),
            hosting.view.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.bottomAnchor, constant: -72),
            hosting.view.leadingAnchor.constraint(greaterThanOrEqualTo: container.safeAreaLayoutGuide.leadingAnchor, constant: 18),
        ]
        NSLayoutConstraint.activate(constraints)
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator
    ) {
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard !context.isCancelled, let fullScreen = context.view(forKey: .to) ?? context.viewController(forKey: .to)?.view else { return }
            self?.attach(to: fullScreen)
        }
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator
    ) {
        coordinator.animate(alongsideTransition: nil) { [weak self, weak playerViewController] context in
            guard !context.isCancelled, let view = playerViewController?.view else { return }
            self?.attach(to: view)
        }
    }

    /// The player stays on screen behind Picture in Picture, so returning needs no work.
    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

struct AutoplayOverlayContainer: View {
    @ObservedObject var coordinator: EpisodeAutoplayCoordinator

    var body: some View {
        if coordinator.state == .countdown,
           let next = coordinator.pendingNextEpisode, let remaining = coordinator.remainingSeconds {
            AutoplayOverlayView(
                coordinator: coordinator, nextEpisode: next, remainingSeconds: remaining,
                isCredits: coordinator.countdownTrigger == .credits
            )
        } else if coordinator.canSkipIntro {
            Button("Skip Intro", systemImage: "forward.fill") {
                coordinator.skipIntro()
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color.white, in: Capsule())
            .foregroundStyle(.black)
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .accessibilityIdentifier("player.skipIntro")
        }
    }
}
