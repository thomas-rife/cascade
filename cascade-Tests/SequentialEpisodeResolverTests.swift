//
//  SequentialEpisodeResolverTests.swift
//  cascade-Tests
//
//  Tests for the deterministic sequential episode resolver.
//

import XCTest
import JellyfinAPI

final class SequentialEpisodeResolverTests: XCTestCase {
    private let seriesID = "series-1"

    // MARK: - Helpers

    private func episode(
        id: String?,
        season: Int?,
        index: Int?,
        seriesID: String?? = nil,
        type: BaseItemKind? = .episode,
        isFolder: Bool? = false,
        userData: UserItemDataDto? = nil
    ) -> BaseItemDto {
        BaseItemDto(
            id: id,
            indexNumber: index,
            isFolder: isFolder,
            parentIndexNumber: season,
            seasonID: "season-\(season ?? -1)",
            seriesID: seriesID ?? self.seriesID,
            type: type,
            userData: userData
        )
    }

    // MARK: - Within-season progression

    func testNormalWithinSeasonProgression() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    // MARK: - Season transition

    func testTransitionBetweenSeasons() {
        let episodes = [
            episode(id: "s1e9", season: 1, index: 9),
            episode(id: "s1e10", season: 1, index: 10),
            episode(id: "s2e1", season: 2, index: 1),
            episode(id: "s2e2", season: 2, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e10", season: 1, index: 10),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s2e1")
    }

    // MARK: - Missing episode numbers

    func testMissingEpisodeNumbersAreSkipped() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e4", season: 1, index: 4),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e4")
    }

    // MARK: - Missing seasons

    func testMissingSeasonIsExcludedFromProgression() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s0e1", season: nil, index: 3),
            episode(id: "s2e1", season: 2, index: 1),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s2e1")
    }

    func testCurrentEpisodeWithMissingSeasonReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s2e1", season: 2, index: 1),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: nil, index: 2),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    func testMissingEpisodeNumberOnCurrentEpisodeReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s2e1", season: 2, index: 1),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: nil),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    // MARK: - Unsorted collections

    func testUnsortedCollectionIsOrderedBeforeResolution() {
        let episodes = [
            episode(id: "s1e3", season: 1, index: 3),
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    // MARK: - End of series

    func testFinalEpisodeReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    // MARK: - Empty collections

    func testEmptyCollectionReturnsNil() {
        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: []
        )

        XCTAssertNil(next)
    }

    // MARK: - Current episode not found

    func testCurrentEpisodeNotFoundReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "unknown", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    // MARK: - Previously watched episodes remain eligible

    func testPreviouslyWatchedEpisodeRemainsEligibleForProgression() {
        let episodes = [
            episode(
                id: "s1e1", season: 1, index: 1,
                userData: UserItemDataDto(isPlayed: true, playbackPositionTicks: 0)
            ),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(
                id: "s1e1", season: 1, index: 1,
                userData: UserItemDataDto(isPlayed: true, playbackPositionTicks: 0)
            ),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e2")
    }

    // MARK: - Specials excluded

    func testSeasonZeroSpecialsAreExcludedFromProgression() {
        let episodes = [
            episode(id: "s0e1", season: 0, index: 1),
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e2")
    }

    func testSpecialCurrentEpisodeReturnsNil() {
        let episodes = [
            episode(id: "s0e1", season: 0, index: 1),
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s0e1", season: 0, index: 1),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    // MARK: - Duplicate entries

    func testDuplicateEntriesDoNotCauseCurrentEpisodeToBeReturned() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    func testIdenticalSeasonAndIndexPreservesOriginalOrdering() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 1),
            episode(id: "s1e3", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e2")
    }

    // MARK: - Missing metadata

    func testCurrentEpisodeWithMissingIDReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: nil, season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    func testCurrentEpisodeWithMissingSeriesIDReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1, seriesID: .some(nil)),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    func testCandidatesWithMissingIDAreExcluded() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: nil, season: 1, index: 2),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    // MARK: - Non-episode types

    func testMoviesDoNotProduceANextEpisode() {
        let episodes = [
            episode(id: "movie", season: nil, index: nil, type: .movie),
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e2")
    }

    func testMovieCurrentEpisodeReturnsNil() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "movie", season: nil, index: nil, type: .movie),
            episodes: episodes
        )

        XCTAssertNil(next)
    }

    func testItemsWithMissingTypeAreExcluded() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "unknown", season: 1, index: 2, type: nil),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    // MARK: - Non-playable items

    func testFolderItemsAreExcludedFromProgression() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2, isFolder: true),
            episode(id: "s1e3", season: 1, index: 3),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e1", season: 1, index: 1),
            episodes: episodes
        )

        XCTAssertEqual(next?.id, "s1e3")
    }

    // MARK: - Other series excluded

    func testEpisodesFromOtherSeriesAreExcluded() {
        let episodes = [
            episode(id: "s1e1", season: 1, index: 1),
            episode(id: "s1e2", season: 1, index: 2),
            episode(id: "s1e3-other", season: 1, index: 3, seriesID: "series-2"),
        ]

        let next = SequentialEpisodeResolver.nextEpisode(
            currentEpisode: episode(id: "s1e2", season: 1, index: 2),
            episodes: episodes
        )

        XCTAssertNil(next)
    }
}


final class SeriesPlaybackSelectionTests: XCTestCase {
    func testResumesLaterEpisodeWithNoEarlierWatchHistory() {
        let first = BaseItemDto(id: "first", indexNumber: 1, parentIndexNumber: 1, type: .episode)
        let later = BaseItemDto(
            id: "later", indexNumber: 4, parentIndexNumber: 2, type: .episode,
            userData: UserItemDataDto(playbackPositionTicks: 60_000_000)
        )
        let selection = SeriesPlaybackSelection.resolve(episodes: [first, later])
        XCTAssertEqual(selection?.episode.id, "later")
        XCTAssertEqual(selection?.label, "Continue S2 E4")
        XCTAssertEqual(selection?.startsFromBeginning, false)
    }

    func testCompletedSeriesReplaysFromZero() {
        let watched = BaseItemDto(
            id: "watched", indexNumber: 1, parentIndexNumber: 1, type: .episode,
            userData: UserItemDataDto(isPlayed: true, playbackPositionTicks: 60_000_000)
        )
        let selection = SeriesPlaybackSelection.resolve(episodes: [watched])
        XCTAssertEqual(selection?.label, "Play Again")
        XCTAssertEqual(selection?.startsFromBeginning, true)
    }

    func testMissingEpisodesAreSkippedByThePlayButton() {
        let missing = BaseItemDto(id: "missing", indexNumber: 1, locationType: .virtual, parentIndexNumber: 1, type: .episode)
        let playable = BaseItemDto(id: "playable", indexNumber: 2, parentIndexNumber: 1, type: .episode)
        XCTAssertEqual(SeriesPlaybackSelection.resolve(episodes: [missing, playable])?.episode.id, "playable")
    }

    func testSpecialsOnlySeriesHasAPlayAction() {
        let special = BaseItemDto(id: "special", indexNumber: 1, parentIndexNumber: 0, type: .episode)
        let selection = SeriesPlaybackSelection.resolve(episodes: [special])
        XCTAssertEqual(selection?.episode.id, "special")
        XCTAssertEqual(selection?.label, "Play")
    }
}
