//
//  EpisodeAutoplayCoordinatorTests.swift
//  cascade-Tests
//
//  Deterministic tests for the automatic-episode-playback coordinator.
//  Countdowns are shortened via the coordinator's countdownDuration property;
//  no test waits the real five-second countdown.
//

import XCTest
import AVFoundation
import JellyfinAPI

// MARK: - Fakes

/// Records stopAndWait calls and reports a fixed position, like the real reporters.
final class FakeAutoplayReporting: AutoplayControllableReporting {
    var suspendAutoStop = false
    private(set) var stopCount = 0

    @discardableResult
    func stopAndWait(isFailed: Bool = false) async -> Int {
        stopCount += 1
        return 42
    }
}

enum FakeError: Error {
    case resolutionFailed
    case prepareFailed
}

// MARK: - Tests

@MainActor
final class EpisodeAutoplayCoordinatorTests: XCTestCase {
    private let seriesID = "series-1"

    // MARK: Helpers

    private func episode(id: String, season: Int, index: Int) -> BaseItemDto {
        BaseItemDto(
            id: id,
            indexNumber: index,
            isFolder: false,
            parentIndexNumber: season,
            seasonID: "season-\(season)",
            seriesID: seriesID,
            type: .episode
        )
    }

    private lazy var clipURL: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let sampleCount = 8_000
        var data = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt32(36 + sampleCount))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // mono
        append(UInt32(sampleCount))
        append(UInt32(sampleCount))
        append(UInt16(1))
        append(UInt16(8))
        data.append(contentsOf: "data".utf8)
        append(UInt32(sampleCount))
        data.append(Data(repeating: 128, count: sampleCount))
        try! data.write(to: url)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }()

    private func makePlayer() -> AVPlayer {
        AVPlayer(url: clipURL)
    }

    private func makeCoordinator(countdown: TimeInterval = 0.3) -> EpisodeAutoplayCoordinator {
        let coordinator = EpisodeAutoplayCoordinator()
        coordinator.countdownDuration = countdown
        return coordinator
    }

    private func fakeTransition(
        for episode: BaseItemDto,
        reporter: FakeAutoplayReporting
    ) -> EpisodeAutoplayCoordinator.PreparedTransition {
        .init(item: AVPlayerItem(url: clipURL), makeReporter: { _ in reporter })
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for condition")
    }

    // MARK: Tests

    func testStartResolvesNextEpisodeAsynchronously() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { _ in self.fakeTransition(for: self.episode(id: "s1e2", season: 1, index: 2), reporter: FakeAutoplayReporting()) }
        )

        await waitUntil { coordinator.state == .armed }
        XCTAssertEqual(coordinator.pendingNextEpisode?.id, "s1e2")
        XCTAssertEqual(reporter.suspendAutoStop, true)
        XCTAssertEqual(coordinator.exitsOnEnd, false)
        XCTAssertEqual(coordinator.currentEpisode?.id, "s1e1")
    }

    func testNaturalEndCountdownsAndTransitionsToNextEpisode() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let originalReporter = FakeAutoplayReporting()
        let newReporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: originalReporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { current in
                current.id == "s1e1" ? self.episode(id: "s1e2", season: 1, index: 2) : nil
            },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: newReporter)
            }
        )

        await waitUntil { coordinator.state == .armed }

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)

        await waitUntil { player.currentItem !== originalItem }

        XCTAssertEqual(prepareCount, 1)
        XCTAssertEqual(originalReporter.stopCount, 1)
        XCTAssertTrue(coordinator.currentReporter === newReporter)
        XCTAssertEqual(coordinator.currentEpisode?.id, "s1e2")

        // The new episode re-resolves for the new episode (nil here — s1e2 is
        // final), which restores the new reporter's normal end-of-playback
        // behavior and returns the coordinator to idle.
        await waitUntil { coordinator.state == .idle }
        XCTAssertEqual(coordinator.pendingNextEpisode, nil)
        XCTAssertEqual(newReporter.suspendAutoStop, false)
        XCTAssertEqual(coordinator.exitsOnEnd, true)
    }

    func testCreditsCountdownAdvancesWhilePlaying() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let newReporter = FakeAutoplayReporting()
        let coordinator = makeCoordinator()
        coordinator.creditsCountdownDuration = 0.3

        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { current in
                current.id == "s1e1" ? self.episode(id: "s1e2", season: 1, index: 2) : nil
            },
            prepareNext: { episode in self.fakeTransition(for: episode, reporter: newReporter) },
            resolveMarkers: { _ in PlaybackMarkers(creditsStart: 0) }
        )
        player.play()

        await waitUntil { coordinator.state == .countdown }
        XCTAssertEqual(coordinator.countdownTrigger, .credits)
        XCTAssertEqual(coordinator.exitsOnEnd, false)

        await waitUntil { player.currentItem !== originalItem }
        XCTAssertEqual(coordinator.currentEpisode?.id, "s1e2")
        XCTAssertTrue(coordinator.currentReporter === newReporter)
    }

    func testPausedCreditsHoldAndWatchCreditsDefersToEnd() async {
        let player = makePlayer()
        var prepareCount = 0
        let coordinator = makeCoordinator(countdown: 5)
        coordinator.creditsCountdownDuration = 0.2

        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: FakeAutoplayReporting())
            },
            resolveMarkers: { _ in PlaybackMarkers(creditsStart: 0) }
        )

        // The player never starts, so the credits timer holds instead of advancing.
        await waitUntil { coordinator.state == .countdown }
        XCTAssertEqual(coordinator.countdownTrigger, .credits)
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(coordinator.state, .countdown)
        XCTAssertEqual(prepareCount, 0)

        coordinator.watchCredits()
        XCTAssertEqual(coordinator.state, .armed)
        XCTAssertNil(coordinator.countdownTrigger)

        // Watching the credits still offers the next episode at the natural end.
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
        await waitUntil { coordinator.state == .countdown }
        XCTAssertEqual(coordinator.countdownTrigger, .end)
        XCTAssertEqual(prepareCount, 0)
    }

    func testNoCreditsMarkerWaitsForEnd() async {
        let player = makePlayer()
        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { episode in self.fakeTransition(for: episode, reporter: FakeAutoplayReporting()) },
            resolveMarkers: { _ in PlaybackMarkers() }
        )

        await waitUntil { coordinator.state == .armed }
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(coordinator.state, .armed)

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
        await waitUntil { coordinator.state == .countdown }
        XCTAssertEqual(coordinator.countdownTrigger, .end)
    }

    func testSkipIntroShowsDuringIntroAndSeeksPastIt() async {
        let player = makePlayer()
        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: episode(id: "s1e1", season: 1, index: 1),
            // Final episode: Skip Intro still works without a next episode.
            resolveNext: { _ in nil },
            prepareNext: { episode in self.fakeTransition(for: episode, reporter: FakeAutoplayReporting()) },
            resolveMarkers: { _ in PlaybackMarkers(intro: 0..<5) }
        )

        await waitUntil { coordinator.canSkipIntro }
        coordinator.skipIntro()
        XCTAssertFalse(coordinator.canSkipIntro)
        await waitUntil { player.currentTime().seconds > 0.5 }
    }

    func testCancelDuringCountdownPreventsTransition() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: FakeAutoplayReporting())
            }
        )

        await waitUntil { coordinator.state == .armed }

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
        await waitUntil { coordinator.state == .countdown }

        coordinator.cancel()

        XCTAssertEqual(coordinator.state, .idle)
        XCTAssertEqual(coordinator.pendingNextEpisode, nil)

        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(prepareCount, 0)
    }

    func testDuplicateEndNotificationsDoNotDoubleTransition() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let originalReporter = FakeAutoplayReporting()
        let newReporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: originalReporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: newReporter)
            }
        )

        await waitUntil { coordinator.state == .armed }

        // Fire the completion notification twice.
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)

        await waitUntil { player.currentItem !== originalItem }

        XCTAssertEqual(prepareCount, 1)
        XCTAssertEqual(originalReporter.stopCount, 1)
    }

    func testResolutionFailureNeverAdvances() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in throw FakeError.resolutionFailed },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: FakeAutoplayReporting())
            }
        )

        await waitUntil { coordinator.state == .idle }
        XCTAssertEqual(coordinator.pendingNextEpisode, nil)
        // Reporter's normal end-of-playback behavior is restored.
        XCTAssertEqual(reporter.suspendAutoStop, false)

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)

        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(prepareCount, 0)
    }

    func testFinalEpisodeDoesNotAutoplay() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e9", season: 1, index: 9),
            resolveNext: { _ in nil },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: FakeAutoplayReporting())
            }
        )

        await waitUntil { coordinator.state == .idle }
        XCTAssertEqual(coordinator.pendingNextEpisode, nil)
        XCTAssertEqual(reporter.suspendAutoStop, false)
        XCTAssertEqual(coordinator.exitsOnEnd, true)

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)

        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(prepareCount, 0)
    }

    func testTransitionFailureRestoresIdleAndReportsError() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let originalReporter = FakeAutoplayReporting()

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: originalReporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { _ in throw FakeError.prepareFailed }
        )

        await waitUntil { coordinator.state == .armed }

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)

        await waitUntil { coordinator.transitionFailure != nil }

        XCTAssertEqual(coordinator.state, .idle)
        XCTAssertEqual(player.currentItem, originalItem)  // item unchanged
        XCTAssertEqual(originalReporter.stopCount, 1)       // old session terminated
    }

    func testAdvanceNowFromIdleIsANoOp() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { _ in
                prepareCount += 1
                return self.fakeTransition(for: self.episode(id: "s1e2", season: 1, index: 2), reporter: FakeAutoplayReporting())
            }
        )

        await waitUntil { coordinator.state == .armed }
        coordinator.cancel()

        coordinator.advanceNow()
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(prepareCount, 0)
        XCTAssertEqual(reporter.stopCount, 0)
    }

    func testStaleResolutionDoesNotClobberState() async {
        let player = makePlayer()
        let reporter = FakeAutoplayReporting()
        var resolveCount = 0

        let coordinator = EpisodeAutoplayCoordinator()
        coordinator.countdownDuration = 0.3

        // Slow resolution from the first (stale) start.
        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in
                resolveCount += 1
                try await Task.sleep(for: .seconds(0.5))
                return self.episode(id: "s1e2", season: 1, index: 2)
            },
            prepareNext: { _ in self.fakeTransition(for: self.episode(id: "s1e2", season: 1, index: 2), reporter: FakeAutoplayReporting()) }
        )

        // Immediately re-start (e.g. a new manual session) — cancels the stale task.
        coordinator.start(
            player: player,
            reporter: reporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { _ in self.fakeTransition(for: self.episode(id: "s1e2", season: 1, index: 2), reporter: FakeAutoplayReporting()) }
        )

        await waitUntil { coordinator.state == .armed }

        // Let the stale task complete; it must bail without clobbering state.
        try? await Task.sleep(for: .milliseconds(600))

        XCTAssertEqual(coordinator.state, .armed)
        XCTAssertEqual(resolveCount, 1)  // stale task completed and bailed
    }

    func testCancelAutoplayDuringCountdownPreventsTransition() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let originalReporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: originalReporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { _ in self.episode(id: "s1e2", season: 1, index: 2) },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: FakeAutoplayReporting())
            }
        )

        await waitUntil { coordinator.state == .armed }

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)
        await waitUntil { coordinator.state == .countdown }

        // The Cancel button path.
        coordinator.cancelAutoplay()

        XCTAssertEqual(coordinator.state, .idle)
        XCTAssertEqual(coordinator.pendingNextEpisode, nil)
        XCTAssertEqual(coordinator.remainingSeconds, nil)
        XCTAssertEqual(originalReporter.suspendAutoStop, false)
        // The session is kept alive for the view's teardown.
        XCTAssertTrue(coordinator.currentReporter === originalReporter)

        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(prepareCount, 0)
        XCTAssertEqual(originalReporter.stopCount, 1)
    }

    func testAdvanceNowDuringCountdownTransitionsExactlyOnce() async {
        let player = makePlayer()
        let originalItem = player.currentItem
        let originalReporter = FakeAutoplayReporting()
        let newReporter = FakeAutoplayReporting()
        var prepareCount = 0

        let coordinator = makeCoordinator()

        coordinator.start(
            player: player,
            reporter: originalReporter,
            episode: episode(id: "s1e1", season: 1, index: 1),
            resolveNext: { current in
                current.id == "s1e1" ? self.episode(id: "s1e2", season: 1, index: 2) : nil
            },
            prepareNext: { episode in
                prepareCount += 1
                return self.fakeTransition(for: episode, reporter: newReporter)
            }
        )

        await waitUntil { coordinator.state == .armed }

        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: originalItem)
        await waitUntil { coordinator.state == .countdown }

        // The Next Episode button path — same operation the countdown would run.
        coordinator.advanceNow()

        await waitUntil { player.currentItem !== originalItem }

        // Wait well past the countdown expiration; still exactly one transition.
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(prepareCount, 1)
        XCTAssertEqual(originalReporter.stopCount, 1)
        XCTAssertTrue(coordinator.currentReporter === newReporter)
    }


    func testRealPlaybackAdvancesTwiceAndAttachesReportersAfterReplacingItem() async {
        let player = makePlayer()
        let coordinator = makeCoordinator()
        let first = episode(id: "e1", season: 1, index: 1)
        let second = episode(id: "e2", season: 1, index: 2)
        let third = episode(id: "e3", season: 1, index: 3)
        var reporters = [FakeAutoplayReporting()]
        coordinator.start(
            player: player,
            reporter: reporters[0],
            episode: first,
            resolveNext: { episode in
                switch episode.id {
                case first.id: second
                case second.id: third
                default: nil
                }
            },
            prepareNext: { _ in
                let item = AVPlayerItem(url: self.clipURL)
                return .init(item: item) { player in
                    XCTAssertTrue(player.currentItem === item)
                    let reporter = FakeAutoplayReporting()
                    reporters.append(reporter)
                    return reporter
                }
            }
        )
        player.play()

        await waitUntil(timeout: 10) { coordinator.currentEpisode?.id == third.id }
        XCTAssertEqual(reporters.map(\.stopCount), [1, 1, 0])
        coordinator.cancel()
    }

    func testCancelledTransitionCannotChangeTheNewSessionOrCreateAReporter() async throws {
        let player = makePlayer()
        let coordinator = makeCoordinator()
        let next = episode(id: "e2", season: 1, index: 2)
        var finishPreparation: CheckedContinuation<EpisodeAutoplayCoordinator.PreparedTransition, Never>?
        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: episode(id: "e1", season: 1, index: 1),
            resolveNext: { _ in next },
            prepareNext: { _ in await withCheckedContinuation { finishPreparation = $0 } }
        )
        await waitUntil { coordinator.state == .armed }
        coordinator.advanceNow()
        await waitUntil { finishPreparation != nil }

        coordinator.start(
            player: player,
            reporter: FakeAutoplayReporting(),
            episode: next,
            resolveNext: { _ in self.episode(id: "e3", season: 1, index: 3) },
            prepareNext: { episode in self.fakeTransition(for: episode, reporter: FakeAutoplayReporting()) }
        )
        await waitUntil { coordinator.state == .armed }
        try XCTUnwrap(finishPreparation).resume(returning: .init(item: AVPlayerItem(url: clipURL)) { _ in
            XCTFail("A cancelled transition must not create a reporter")
            return FakeAutoplayReporting()
        })
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(coordinator.state, .armed)
        XCTAssertEqual(coordinator.pendingNextEpisode?.id, "e3")
        coordinator.cancel()
    }
}
