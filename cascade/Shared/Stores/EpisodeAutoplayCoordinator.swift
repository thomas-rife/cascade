//
//  EpisodeAutoplayCoordinator.swift
//  cascade
//

import AVFoundation
import Combine
import Foundation
import JellyfinAPI

/// Where an episode's intro and end credits are, in seconds.
struct PlaybackMarkers: Equatable, Sendable {
    var intro: Range<TimeInterval>?
    var creditsStart: TimeInterval?
}

@MainActor
protocol AutoplayControllableReporting: AnyObject {
    var suspendAutoStop: Bool { get set }

    @discardableResult
    func stopAndWait(isFailed: Bool) async -> Int
}

@MainActor
final class EpisodeAutoplayCoordinator: ObservableObject {
    enum State: Equatable {
        case idle
        case resolving
        case armed
        case countdown
        case transitioning
    }

    /// What started the countdown. Credits countdowns run while the episode
    /// keeps playing; end countdowns run on the final frame.
    enum CountdownTrigger: Equatable {
        case credits
        case end
    }

    struct PreparedTransition {
        let item: AVPlayerItem
        // A reporter binds its observers to the player's current item.
        let makeReporter: (AVPlayer) -> AutoplayControllableReporting
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var pendingNextEpisode: BaseItemDto?
    @Published private(set) var remainingSeconds: TimeInterval?
    @Published private(set) var currentEpisode: BaseItemDto?
    @Published private(set) var transitionFailure: Error?
    @Published private(set) var countdownTrigger: CountdownTrigger?
    @Published private(set) var canSkipIntro = false

    var countdownDuration: TimeInterval = 5
    var creditsCountdownDuration: TimeInterval = 10
    var currentReporter: AutoplayControllableReporting? { reporter }
    var exitsOnEnd: Bool { state == .idle }

    private weak var player: AVPlayer?
    private weak var activeItem: AVPlayerItem?
    private var reporter: AutoplayControllableReporting?
    private var resolveNextClosure: ((BaseItemDto) async throws -> BaseItemDto?)?
    private var prepareNextClosure: ((BaseItemDto) async throws -> PreparedTransition)?
    private var resolveMarkersClosure: ((BaseItemDto) async -> PlaybackMarkers)?

    private var resolutionTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    private var completionObserver: NSObjectProtocol?
    private var itemStatusObserver: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private weak var timeObserverPlayer: AVPlayer?
    private var creditsStart: TimeInterval?
    private var introRange: Range<TimeInterval>?
    private var creditsDismissed = false
    private var hasEnded = false
    private var generation = 0

    func start(
        player: AVPlayer,
        reporter: AutoplayControllableReporting,
        episode: BaseItemDto,
        resolveNext: @escaping (BaseItemDto) async throws -> BaseItemDto?,
        prepareNext: @escaping (BaseItemDto) async throws -> PreparedTransition,
        resolveMarkers: ((BaseItemDto) async -> PlaybackMarkers)? = nil
    ) {
        cancel()
        self.player = player
        self.reporter = reporter
        resolveNextClosure = resolveNext
        prepareNextClosure = prepareNext
        resolveMarkersClosure = resolveMarkers
        transitionFailure = nil
        arm(for: episode)
    }

    /// Discards the session after the presenter has taken its reporter for teardown.
    func cancel() {
        resetAutoplay()
        reporter?.suspendAutoStop = false
        reporter = nil
        player = nil
        activeItem = nil
        currentEpisode = nil
    }

    /// Stops autoplay and lets the presenter retain the current playback session.
    func cancelAutoplay() {
        let finished = hasEnded && state != .transitioning
        resetAutoplay()
        reporter?.suspendAutoStop = false
        if finished, let reporter {
            Task { await reporter.stopAndWait(isFailed: false) }
        }
    }

    /// Hides a credits countdown and keeps playing. Autoplay re-offers the next
    /// episode when the credits finish, or when the viewer rewinds and returns.
    func watchCredits() {
        guard state == .countdown, countdownTrigger == .credits else { return }
        countdownTask?.cancel()
        countdownTask = nil
        creditsDismissed = true
        countdownTrigger = nil
        remainingSeconds = nil
        state = .armed
        if hasEnded { beginCountdown(.end) }
    }

    /// Jumps to the end of the intro.
    func skipIntro() {
        guard let introRange, let player else { return }
        canSkipIntro = false
        player.seek(
            to: CMTime(seconds: introRange.upperBound, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600)
        )
    }

    func advanceNow() {
        guard state == .countdown || state == .armed,
              let next = pendingNextEpisode, let player, let activeItem,
              player.currentItem === activeItem,
              let reporter, let prepareNextClosure else { return }

        countdownTask?.cancel()
        countdownTask = nil
        state = .transitioning
        countdownTrigger = nil
        remainingSeconds = nil
        let generation = self.generation

        transitionTask = Task { [weak self] in
            do {
                // Negotiation can overlap the final report. The new item's reporter
                // starts only after the previous session has stopped.
                async let stopped = reporter.stopAndWait(isFailed: false)
                let transition = try await prepareNextClosure(next)
                _ = await stopped

                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.removeObservers()
                player.replaceCurrentItem(with: transition.item)
                self.reporter = transition.makeReporter(player)
                self.arm(for: next)
                player.play()
            } catch {
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.resetAutoplay()
                reporter.suspendAutoStop = false
                self.transitionFailure = error
            }
        }
    }

    private func arm(for episode: BaseItemDto) {
        activeItem = player?.currentItem
        currentEpisode = episode
        hasEnded = false
        creditsStart = nil
        introRange = nil
        canSkipIntro = false
        creditsDismissed = false
        countdownTrigger = nil
        pendingNextEpisode = nil
        remainingSeconds = nil
        reporter?.suspendAutoStop = true
        state = .resolving
        installObservers()

        let generation = self.generation
        let resolveNextClosure = self.resolveNextClosure
        let resolveMarkersClosure = self.resolveMarkersClosure
        resolutionTask = Task { [weak self] in
            async let markers = resolveMarkersClosure?(episode)
            let next = try? await resolveNextClosure?(episode)
            let resolvedMarkers = await markers
            guard let self, self.generation == generation, !Task.isCancelled else { return }
            // Skip Intro works even on a final episode with nothing to autoplay.
            self.introRange = resolvedMarkers?.intro
            if let player = self.player { self.updateIntro(at: player.currentTime().seconds) }
            guard let next else {
                self.state = .idle
                self.reporter?.suspendAutoStop = false
                if self.hasEnded, let reporter = self.reporter {
                    await reporter.stopAndWait(isFailed: false)
                }
                return
            }
            self.pendingNextEpisode = next
            self.creditsStart = resolvedMarkers?.creditsStart
            self.state = .armed
            if self.hasEnded {
                self.beginCountdown(.end)
            } else if let player = self.player {
                self.playbackTimeChanged(player.currentTime().seconds)
            }
        }
    }

    private func updateIntro(at time: Double) {
        let showsSkip = introRange.map { time.isFinite && $0.lowerBound <= time && time < $0.upperBound - 1 } ?? false
        if canSkipIntro != showsSkip { canSkipIntro = showsSkip }
    }

    private func playbackTimeChanged(_ time: Double) {
        updateIntro(at: time)
        guard time.isFinite, let creditsStart else { return }
        if time < creditsStart - 1 {
            // Rewinding before the credits offers the next episode again.
            creditsDismissed = false
            if state == .countdown, countdownTrigger == .credits {
                countdownTask?.cancel()
                countdownTask = nil
                countdownTrigger = nil
                remainingSeconds = nil
                state = .armed
            }
        } else if state == .armed, !hasEnded, !creditsDismissed, time >= creditsStart {
            beginCountdown(.credits)
        }
    }

    private func beginCountdown(_ trigger: CountdownTrigger) {
        countdownTask?.cancel()
        state = .countdown
        countdownTrigger = trigger
        let clock = ContinuousClock()
        let duration = trigger == .credits ? creditsCountdownDuration : countdownDuration
        let start = clock.now
        remainingSeconds = duration.rounded(.up)

        countdownTask = Task { [weak self] in
            var deadline = start.advanced(by: .seconds(duration))
            var lastTick = start
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, self.state == .countdown, let player = self.player else { return }
                let now = clock.now
                defer { lastTick = now }

                switch self.countdownTrigger {
                case .end:
                    let itemDuration = player.currentItem?.duration.seconds ?? .nan
                    if player.timeControlStatus == .playing ||
                        (itemDuration.isFinite && player.currentTime().seconds < itemDuration - 1) {
                        // Playing again is a temporary interruption. Re-arm for the next natural end.
                        self.hasEnded = false
                        self.countdownTrigger = nil
                        self.remainingSeconds = nil
                        self.state = .armed
                        return
                    }
                case .credits:
                    // A paused viewer hasn't chosen to move on. Hold the timer until playback resumes.
                    if player.timeControlStatus == .paused, !self.hasEnded {
                        deadline = deadline.advanced(by: lastTick.duration(to: now))
                        continue
                    }
                case nil:
                    return
                }

                let remaining = now.duration(to: deadline).components
                let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
                if seconds <= 0 {
                    self.advanceNow()
                    return
                }
                let displaySeconds = seconds.rounded(.up)
                if self.remainingSeconds != displaySeconds { self.remainingSeconds = displaySeconds }
            }
        }
    }

    private func resetAutoplay() {
        generation += 1
        resolutionTask?.cancel()
        countdownTask?.cancel()
        transitionTask?.cancel()
        resolutionTask = nil
        countdownTask = nil
        transitionTask = nil
        removeObservers()
        resolveNextClosure = nil
        prepareNextClosure = nil
        resolveMarkersClosure = nil
        hasEnded = false
        creditsStart = nil
        introRange = nil
        canSkipIntro = false
        creditsDismissed = false
        state = .idle
        countdownTrigger = nil
        pendingNextEpisode = nil
        remainingSeconds = nil
    }

    private func installObservers() {
        guard let activeItem else { return }
        let generation = self.generation
        completionObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: activeItem,
            queue: .main
        ) { [weak self, weak activeItem] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation, let activeItem, self.activeItem === activeItem,
                      self.state == .resolving || self.state == .armed || self.state == .countdown else { return }
                // A running credits countdown keeps counting on the final frame.
                self.hasEnded = true
                if self.state == .armed { self.beginCountdown(.end) }
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: activeItem,
            queue: .main
        ) { [weak self, weak activeItem] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated {
                guard let activeItem else { return }
                self?.handleFailure(of: activeItem, generation: generation, error: error)
            }
        }
        if let player {
            let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
            timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, self.generation == generation, self.player?.currentItem === self.activeItem else { return }
                    self.playbackTimeChanged(time.seconds)
                }
            }
            timeObserverPlayer = player
        }
        itemStatusObserver = activeItem.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                self?.handleFailure(of: item, generation: generation, error: item.error)
            }
        }
    }

    private func handleFailure(of item: AVPlayerItem, generation: Int, error: Error?) {
        guard self.generation == generation, activeItem === item else { return }
        let reporter = reporter
        resetAutoplay()
        reporter?.suspendAutoStop = false
        Task { await reporter?.stopAndWait(isFailed: true) }
        transitionFailure = error ?? URLError(.cannotDecodeContentData)
    }

    private func removeObservers() {
        if let completionObserver {
            NotificationCenter.default.removeObserver(completionObserver)
            self.completionObserver = nil
        }
        if let failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            self.failureObserver = nil
        }
        if let timeObserver {
            timeObserverPlayer?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
            timeObserverPlayer = nil
        }
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
    }
}
