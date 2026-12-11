import JellyfinAPI
import SwiftUI

#if os(iOS)
/// The detail page's checkmark opposite the back button: outlined until watched, then filled.
struct WatchedToolbarButton: View {
    let isPlayed: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlayed ? "checkmark.circle.fill" : "checkmark.circle")
        }
        .accessibilityLabel(isPlayed ? "Mark \(label) as Unwatched" : "Mark \(label) as Watched")
    }
}
#endif

struct WatchedToggleButton: View {
    let isPlayed: Bool
    let action: () -> Void

    var body: some View {
        Button(
            isPlayed ? "Mark as Unwatched" : "Mark as Watched",
            systemImage: isPlayed ? "eye.slash" : "checkmark.circle",
            action: action
        )
    }
}

/// The movie page's ⋯ menu: tracks, a one-time quality override, versions, watched state and file info.
struct MovieOptionsMenu<MenuLabel: View>: View {
    @ObservedObject var options: MoviePlaybackOptions
    let retry: () -> Void
    var showFileInfo: (() -> Void)?
    var isPlayed = false
    var toggleWatched: (() -> Void)?
    @ViewBuilder let label: () -> MenuLabel

    var body: some View {
        Menu {
            if options.isLoading {
                Text("Loading tracks…")
            } else if options.errorMessage != nil {
                Button("Try Again", systemImage: "arrow.clockwise", action: retry)
            } else {
                Menu {
                    PlaybackTrackPicker(options: options, type: .audio)
                        .pickerStyle(.inline)
                } label: {
                    Label("Audio", systemImage: "speaker.wave.2")
                }

                Menu {
                    PlaybackTrackPicker(options: options, type: .subtitle)
                        .pickerStyle(.inline)
                } label: {
                    Label("Subtitles", systemImage: "captions.bubble")
                }
            }

            QualityOverrideMenu(override: $options.qualityOverride)

            let versions = options.versions
            if versions.count > 1 {
                let current = versions.first { $0.id == options.selection.mediaSourceID } ?? versions.first
                Menu {
                    ForEach(versions) { version in
                        Button {
                            options.selectVersion(version)
                        } label: {
                            if version.id == current?.id {
                                Label(version.title, systemImage: "checkmark")
                            } else {
                                Text(version.title)
                            }
                        }
                    }
                } label: {
                    Label("Version", systemImage: "square.stack")
                    Text(current?.title ?? "")
                }
            }

            if let toggleWatched {
                Divider()
                WatchedToggleButton(isPlayed: isPlayed, action: toggleWatched)
            }

            if let showFileInfo {
                Divider()
                Button("File Info", systemImage: "info.circle", action: showFileInfo)
            }
        } label: {
            label()
        }
        .accessibilityLabel("Playback Options")
        .accessibilityIdentifier("movie.options")
    }
}

/// Overrides the Settings quality for plays started from the current page.
struct QualityOverrideMenu: View {
    @Binding var override: PlaybackQualityPreset?
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        Menu {
            Picker("Quality", selection: $override) {
                Text("Default (\(settingsStore.playbackQuality.title))").tag(nil as PlaybackQualityPreset?)
                ForEach(PlaybackQualityPreset.allCases.reversed()) { preset in
                    Text(preset.title).tag(preset as PlaybackQualityPreset?)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Quality", systemImage: "dial.medium")
            Text(override?.title ?? "Default")
        }
    }
}

private struct PlaybackTrackPicker: View {
    @ObservedObject var options: MoviePlaybackOptions
    let type: MediaStreamType

    var body: some View {
        let isAudio = type == .audio
        let tracks = options.streams.filter { $0.type == type && $0.index != nil }
        Picker(
            isAudio ? "Audio" : "Subtitles",
            selection: isAudio ? $options.selection.audioStreamIndex : $options.selection.subtitleStreamIndex
        ) {
            Text("Automatic").tag(nil as Int?)
            if !isAudio {
                Text("Off").tag(-1 as Int?)
            }
            ForEach(tracks, id: \.index) { track in
                Text(title(for: track)).tag(track.index)
            }
            if tracks.isEmpty {
                Text(isAudio ? "No audio tracks available" : "No subtitle tracks available")
                    .disabled(true)
            }
        }
    }

    private func title(for stream: MediaStream) -> String {
        var title = stream.displayTitle ?? ""
        if title.isEmpty {
            var parts = [stream.language, stream.title, stream.codec?.uppercased()]
                .compactMap { $0 }.filter { !$0.isEmpty }
            if let channels = stream.channels { parts.append("\(channels)ch") }
            title = parts.isEmpty ? "Track \(stream.index ?? 0)" : parts.joined(separator: " • ")
        }
        if stream.isForced == true, !title.localizedCaseInsensitiveContains("forced") {
            title += " • Forced"
        }
        return title
    }
}

struct EpisodeTrackRequest: Identifiable {
    let id: String
    let title: String
    let options: MoviePlaybackOptions
}

struct EpisodeTrackMenu: View {
    let title: String
    let action: () -> Void
    var isPlayed = false
    var toggleWatched: (() -> Void)?

    var body: some View {
        Menu {
            Button("Audio & Subtitles", systemImage: "captions.bubble", action: action)
            if let toggleWatched {
                WatchedToggleButton(isPlayed: isPlayed, action: toggleWatched)
            }
        } label: {
            Image(systemName: "ellipsis")
                #if os(iOS)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
                #elseif os(tvOS)
                .font(.headline)
                .tvActionLabel()
                #endif
        }
        .accessibilityLabel("Options for \(title)")
        .accessibilityIdentifier("episode.options")
    }
}

struct EpisodeTrackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var options: MoviePlaybackOptions

    let title: String
    let itemID: String

    @State private var retryCount = 0

    var body: some View {
        NavigationStack {
            List {
                if options.isLoading {
                    ProgressView("Loading tracks…")
                } else if let errorMessage = options.errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { retryCount += 1 }
                } else {
                    if options.versions.count > 1 {
                        Section("Version") {
                            ForEach(options.versions) { version in
                                Button {
                                    options.selectVersion(version)
                                } label: {
                                    HStack {
                                        Text(version.title)
                                        Spacer()
                                        if version.id == options.selection.mediaSourceID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Section("Audio") {
                        PlaybackTrackPicker(options: options, type: .audio)
                            .pickerStyle(.inline)
                            .labelsHidden()
                    }
                    Section("Subtitles") {
                        PlaybackTrackPicker(options: options, type: .subtitle)
                            .pickerStyle(.inline)
                            .labelsHidden()
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task(id: retryCount) {
            let service = sessionStore.service
            let userID = sessionStore.activeAccount?.userID
            if retryCount == 0, let service, let userID,
               options.prefetchedDetails(for: service, userID: userID)?.id == itemID,
               options.errorMessage == nil { return }
            await options.load(itemID: itemID, service: service, userID: userID)
        }
    }
}

#if os(iOS)
/// The small round buttons beside Play.
struct PlaybackCircleLabel: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.headline)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: Circle())
    }
}

struct MoviePlaybackPill: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
    }
}
#endif
