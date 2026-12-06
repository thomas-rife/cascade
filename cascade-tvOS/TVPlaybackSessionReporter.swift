//
//  TVPlaybackSessionReporter.swift
//  cascade-tvOS
//
//  Created by Thomas Rife on 6/1/26.
//

import AVFoundation
import Foundation

final class TVPlaybackSessionReporter: AutoplayControllableReporting {
    private let player: AVPlayer
    private let service: JellyfinService
    private let session: PreparedPlaybackSession
    private let startTask: Task<Void, Never>

    private var timeObserver: Any?
    private var completionObserver: NSObjectProtocol?
    private var progressTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var stoppedPosition: Int?
    var suspendAutoStop = false

    init(player: AVPlayer, service: JellyfinService, session: PreparedPlaybackSession) {
        self.player = player
        self.service = service
        self.session = session
        startTask = Task { try? await service.reportPlaybackStart(for: session) }

        let interval = CMTime(seconds: 10, preferredTimescale: 1_000)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.reportProgress(at: time) }
        }
        if let item = player.currentItem {
            completionObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.suspendAutoStop else { return }
                    self.stop()
                }
            }
        }
    }

    isolated deinit {
        removeObservers()
    }

    func stop(isFailed: Bool = false) {
        guard stopTask == nil else { return }
        let ticks = positionTicks(at: player.currentTime())
        stoppedPosition = ticks
        removeObservers()

        let progressTask = progressTask
        stopTask = Task { [service, session, startTask] in
            await startTask.value
            await progressTask?.value
            try? await service.reportPlaybackProgress(for: session, positionTicks: ticks, isPaused: true)
            try? await service.reportPlaybackStopped(for: session, positionTicks: ticks, isFailed: isFailed)
        }
    }

    @discardableResult
    func stopAndWait(isFailed: Bool = false) async -> Int {
        stop(isFailed: isFailed)
        await stopTask?.value
        return stoppedPosition ?? 0
    }

    private func reportProgress(at time: CMTime) {
        guard stopTask == nil, progressTask == nil else { return }
        let ticks = positionTicks(at: time)
        let paused = player.timeControlStatus != .playing
        progressTask = Task { [weak self, service, session, startTask] in
            await startTask.value
            try? await service.reportPlaybackProgress(for: session, positionTicks: ticks, isPaused: paused)
            self?.progressTask = nil
        }
    }

    private func removeObservers() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let completionObserver {
            NotificationCenter.default.removeObserver(completionObserver)
            self.completionObserver = nil
        }
    }

    private func positionTicks(at time: CMTime) -> Int {
        let seconds = time.seconds
        guard seconds.isFinite, seconds >= 0 else { return session.startTimeTicks ?? 0 }
        return Int(seconds * 10_000_000)
    }
}
