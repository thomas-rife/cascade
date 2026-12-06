import Combine
import Foundation
import JellyfinAPI

@MainActor
final class MoviePlaybackOptions: ObservableObject {
    @Published private(set) var details: BaseItemDto?
    @Published private(set) var isLoading = true
    @Published private(set) var errorMessage: String?
    @Published var selection = MovieTrackSelection()
    /// Quality for plays started from this page; nil follows Settings.
    @Published var qualityOverride: PlaybackQualityPreset?

    private weak var detailsService: JellyfinService?
    private var detailsUserID: String?

    var mediaSource: MediaSourceInfo? {
        details?.mediaSource(withID: selection.mediaSourceID)
    }

    var streams: [MediaStream] { details?.streams(for: mediaSource) ?? [] }

    var versions: [MovieVersion] {
        (details?.mediaSources ?? []).enumerated().compactMap { index, source in
            guard let id = source.id, !id.isEmpty else { return nil }
            let name = source.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let filename = source.path?.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init)
            let title = [name, filename].compactMap { $0 }.first { !$0.isEmpty }
            return MovieVersion(id: id, title: title ?? "Version \(index + 1)")
        }
    }

    func selectVersion(_ version: MovieVersion) {
        guard version.id != selection.mediaSourceID,
              details?.mediaSources?.contains(where: { $0.id == version.id }) == true else { return }
        // Stream indices belong to the selected file.
        selection = MovieTrackSelection(mediaSourceID: version.id)
    }

    func prefetchedDetails(for service: JellyfinService, userID: String) -> BaseItemDto? {
        guard detailsService === service, detailsUserID == userID else { return nil }
        return details
    }

    func fileInfo(for movie: BaseItemDto) -> MovieFileInfo {
        MovieFileInfo(
            movie: movie,
            details: details,
            mediaSourceID: selection.mediaSourceID,
            audioStreamIndex: selection.audioStreamIndex
        )
    }

    func load(itemID: String?, service: JellyfinService?, userID: String?) async {
        guard !Task.isCancelled else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard let itemID, let service, let userID else {
            errorMessage = "File details are unavailable. Try again once connected."
            return
        }

        do {
            let item = try await service.fetchMediaDetails(itemID: itemID, userID: userID)
            try Task.checkCancellation()
            let isSameItem = prefetchedDetails(for: service, userID: userID)?.id == itemID
            let retainedSource = isSameItem ? selection.mediaSourceID : nil
            let sourceID = item.mediaSource(withID: retainedSource)?.id
            if !isSameItem || selection.mediaSourceID != sourceID {
                selection = MovieTrackSelection(mediaSourceID: sourceID)
            }
            detailsService = service
            detailsUserID = userID
            details = item
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "Couldn't load file details. \(error.localizedDescription)"
        }
    }
}

struct MovieVersion: Identifiable {
    let id: String
    let title: String
}

extension BaseItemDto {
    func mediaSource(withID id: String?) -> MediaSourceInfo? {
        if let id, let source = mediaSources?.first(where: { $0.id == id }) { return source }
        return mediaSources?.first
    }

    func streams(for source: MediaSourceInfo?) -> [MediaStream] {
        if let streams = source?.mediaStreams { return streams }
        // Item-level streams describe the primary file, and may reuse the indices
        // from an alternate file for completely different tracks.
        guard source == nil || source?.id == mediaSources?.first?.id else { return [] }
        return mediaStreams ?? []
    }
}

/// Formats source file details consistently for the iOS and tvOS movie pages.
struct MovieFileInfo {
    let movie: BaseItemDto
    let details: BaseItemDto?
    let mediaSourceID: String?
    let audioStreamIndex: Int?

    private var item: BaseItemDto { details ?? movie }

    private var mediaSource: MediaSourceInfo? {
        item.mediaSource(withID: mediaSourceID) ?? movie.mediaSource(withID: mediaSourceID)
    }

    private var usesPrimarySource: Bool {
        mediaSource == nil || mediaSource?.id == (item.mediaSources?.first ?? movie.mediaSources?.first)?.id
    }

    private var streams: [MediaStream] {
        mediaSource?.mediaStreams ?? (usesPrimarySource ? (item.mediaStreams ?? movie.mediaStreams ?? []) : [])
    }

    private var videoStream: MediaStream? {
        streams.first(where: { $0.type == .video })
            ?? (usesPrimarySource ? movie.mediaStreams?.first(where: { $0.type == .video }) : nil)
    }

    private var audioStream: MediaStream? {
        audioStreams.first(where: { audioStreamIndex != nil && $0.index == audioStreamIndex })
            ?? defaultAudioStream
    }

    private var audioStreams: [MediaStream] {
        streams.filter { $0.type == .audio }
    }

    private var defaultAudioStream: MediaStream? {
        let index = mediaSource?.defaultAudioStreamIndex
        return audioStreams.first(where: { index != nil && $0.index == index })
            ?? audioStreams.first(where: { $0.isDefault == true })
            ?? audioStreams.first
    }

    var defaultAudioTrackText: String? {
        guard let stream = defaultAudioStream else { return nil }
        let description = [stream.displayTitle, stream.title, stream.language?.capitalized]
            .compactMap { $0 }
            .first { !$0.isEmpty }
        if let description { return description }
        return stream.index.map { "Track \($0)" }
    }

    var summary: String? {
        let parts = [resolutionText, audioFormatText]
            .compactMap { $0 }

        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " • ")
    }

    private var resolutionText: String? {
        let width = videoStream?.width ?? (usesPrimarySource ? movie.width : nil)
        let height = videoStream?.height ?? (usesPrimarySource ? movie.height : nil)

        guard let width, let height else { return nil }

        if width >= 3800 || height >= 2100 {
            return "4K"
        } else if width >= 2500 || height >= 1400 {
            return "1440p"
        } else if width >= 1900 || height >= 1000 {
            return "1080p"
        } else if width >= 1200 || height >= 700 {
            return "720p"
        } else {
            return "\(height)p"
        }
    }

    private var bitrateText: String? {
        let streamBitrate = streams
            .filter { $0.type == .video || $0.type == .audio }
            .compactMap(\.bitRate).reduce(0, +)
        let bitrate = mediaSource?.bitrate ?? streamBitrate
        guard bitrate > 0 else { return nil }

        let megabits = Double(bitrate) / 1_000_000
        if megabits >= 10 {
            return String(format: "%.0f Mbps", megabits)
        } else {
            return String(format: "%.1f Mbps", megabits)
        }
    }

    private var audioFormatText: String? {
        guard let audioStream else { return nil }

        var parts: [String] = []

        if let codec = audioStream.codec?.uppercased(), !codec.isEmpty {
            parts.append(codec)
        }

        if let channels = audioStream.channels {
            let channelText: String
            switch channels {
            case 1:
                channelText = "Mono"
            case 2:
                channelText = "Stereo"
            case 6:
                channelText = "5.1"
            case 8:
                channelText = "7.1"
            default:
                channelText = "\(channels)ch"
            }

            parts.append(channelText)
        }

        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " ")
    }

    private var subtitleTracksText: String? {
        let subtitleTitles = streams.filter { $0.type == .subtitle && $0.index != nil }.map { stream in
            var parts = [stream.language?.capitalized ?? "Unknown"]
            if stream.isForced == true {
                parts.append("Forced")
            }
            return parts.joined(separator: " ")
        }

        guard !subtitleTitles.isEmpty else { return nil }
        return subtitleTitles.joined(separator: ", ")
    }

    private var containerText: String? {
        mediaSource?.container?.uppercased() ?? (usesPrimarySource ? movie.container?.uppercased() : nil)
    }

    private var videoCodecText: String? {
        videoStream?.codec?.uppercased()
    }

    private var filenameText: String? {
        guard let path = mediaSource?.path ?? (usesPrimarySource ? item.path ?? movie.path : nil) else { return nil }
        return path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init)
    }

    var technicalRows: [(label: String, value: String)] {
        availableRows([
            ("Resolution", resolutionText),
            ("Bitrate", bitrateText),
            ("Container", containerText),
            ("Video Codec", videoCodecText),
            ("Audio Format", audioFormatText)
        ])
    }

    var glanceRows: [(label: String, value: String)] {
        Array(availableRows([
            ("Source Bitrate", bitrateText),
            ("Audio Language", audioStream?.language?.capitalized),
            ("Video Codec", videoCodecText),
            ("Container", containerText)
        ]).prefix(3))
    }

    var rows: [(label: String, value: String)] {
        availableRows([("Filename", filenameText)]) + technicalRows
            + availableRows([("Subtitle Tracks", subtitleTracksText)])
    }

    private func availableRows(_ rows: [(String, String?)]) -> [(label: String, value: String)] {
        rows.compactMap { label, value in
            guard let value, !value.isEmpty else { return nil }
            return (label, value)
        }
    }
}
