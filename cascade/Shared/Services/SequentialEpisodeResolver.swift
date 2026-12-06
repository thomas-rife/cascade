//
//  SequentialEpisodeResolver.swift
//  cascade
//
//  Shared, deterministic sequential episode resolution.
//

import Foundation
import JellyfinAPI

/// Determines which episode chronologically follows the currently playing
/// episode within a series, regardless of watch history.
///
/// This is intentionally separate from the Next Up resolution: Next Up is
/// about where the user left off in a series; sequential resolution is about
/// what comes next in the series. Previously watched episodes remain
/// eligible for sequential playback.
///
/// The algorithm is pure and side-effect free: it never performs network
/// requests, creates players, reads watch progress, or depends on SwiftUI, so
/// it is independently testable.
enum SequentialEpisodeResolver {

    /// Returns the episode that immediately follows `currentEpisode` in the
    /// series, or nil when no subsequent episode exists or the current
    /// episode cannot be reliably positioned.
    ///
    /// - Parameters:
    ///   - currentEpisode: The episode currently playing.
    ///   - episodes: The candidate episode collection for the current
    ///     episode's series. May be unordered and may contain duplicates.
    /// - Returns: The next episode in the series, or nil.
    static func nextEpisode(currentEpisode: BaseItemDto, episodes: [BaseItemDto]) -> BaseItemDto? {
        guard let id = identifier(of: currentEpisode), let seriesID = currentEpisode.seriesID else { return nil }
        return successors(in: episodes, seriesID: seriesID)[id]
    }

    static func identifier(of episode: BaseItemDto) -> String? {
        guard let id = episode.id, !id.isEmpty,
              episode.type == .episode, episode.isFolder != true, episode.locationType != .virtual,
              let season = episode.parentIndexNumber, season != 0,
              episode.indexNumber != nil else { return nil }
        return id
    }

    static func successors(in episodes: [BaseItemDto], seriesID: String) -> [String: BaseItemDto] {
        var seen = Set<String>()
        let ordered = episodes.compactMap { episode -> (id: String, season: Int, index: Int, item: BaseItemDto)? in
            guard episode.seriesID == seriesID, let id = identifier(of: episode),
                  let season = episode.parentIndexNumber, let index = episode.indexNumber,
                  seen.insert(id).inserted else { return nil }
            return (id, season, index, episode)
        }.sorted { ($0.season, $0.index) < ($1.season, $1.index) }

        // Swift's stable sort keeps server order for episodes with identical numbers.
        return Dictionary(uniqueKeysWithValues: zip(ordered, ordered.dropFirst()).map { ($0.id, $1.item) })
    }
}

nonisolated struct SeriesPlaybackSelection: Equatable {
    let episode: BaseItemDto
    let label: String
    let startsFromBeginning: Bool

    static func resolve(episodes: [BaseItemDto]) -> Self? {
        let playable = episodes.filter {
            $0.type == .episode && $0.id?.isEmpty == false && $0.isFolder != true && $0.locationType != .virtual
        }.sorted {
            let lhs = ($0.parentIndexNumber ?? Int.max, $0.indexNumber ?? Int.max)
            let rhs = ($1.parentIndexNumber ?? Int.max, $1.indexNumber ?? Int.max)
            return lhs < rhs
        }
        let regular = playable.filter { $0.parentIndexNumber != 0 }
        let candidates = regular.isEmpty ? playable : regular
        guard let first = candidates.first else { return nil }

        if let resumable = candidates.filter({
            !isWatched($0) && ($0.userData?.playbackPositionTicks ?? 0) > 0
        }).max(by: {
            ($0.userData?.lastPlayedDate ?? .distantPast) < ($1.userData?.lastPlayedDate ?? .distantPast)
        }) {
            return Self(episode: resumable, label: continueLabel(resumable), startsFromBeginning: false)
        }

        guard let lastWatched = candidates.lastIndex(where: isWatched) else {
            return Self(episode: first, label: "Play", startsFromBeginning: false)
        }
        let next = candidates.dropFirst(lastWatched + 1).first ?? candidates.first(where: { !isWatched($0) })
        if let next {
            return Self(episode: next, label: continueLabel(next), startsFromBeginning: false)
        }
        return Self(episode: first, label: "Play Again", startsFromBeginning: true)
    }

    private static func isWatched(_ episode: BaseItemDto) -> Bool {
        episode.userData?.isPlayed == true || (episode.userData?.playedPercentage ?? 0) >= 100
    }

    private static func continueLabel(_ episode: BaseItemDto) -> String {
        guard let season = episode.parentIndexNumber, let number = episode.indexNumber else {
            return "Continue"
        }
        return "Continue S\(season) E\(number)"
    }
}
