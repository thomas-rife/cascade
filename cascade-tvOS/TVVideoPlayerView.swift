//
//  TVVideoPlayerView.swift
//  cascade-tvOS
//

import AVKit
import JellyfinAPI
import SwiftUI

struct TVVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    var showsPlaybackControls = true

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = showsPlaybackControls
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
        if controller.showsPlaybackControls != showsPlaybackControls {
            controller.showsPlaybackControls = showsPlaybackControls
        }
    }
}

struct TVEpisodePlayerView: View {
    let player: AVPlayer
    @ObservedObject var coordinator: EpisodeAutoplayCoordinator
    @FocusState private var action: Action?

    private enum Action: Hashable {
        case next, cancel, skipIntro
    }

    var body: some View {
        let isCountingDown = coordinator.state == .countdown
        ZStack(alignment: .bottomTrailing) {
            TVVideoPlayerView(player: player, showsPlaybackControls: !isCountingDown)
                .ignoresSafeArea()
            if isCountingDown, let remaining = coordinator.remainingSeconds {
                VStack(alignment: .trailing, spacing: 18) {
                    if let title = coordinator.pendingNextEpisode?.name {
                        Text(title)
                            .font(.headline)
                            .lineLimit(2)
                    }
                    HStack(spacing: 24) {
                        Button("Next Episode (\(Int(remaining.rounded(.up))))") { coordinator.advanceNow() }
                            .focused($action, equals: .next)
                        if coordinator.countdownTrigger == .credits {
                            Button("Watch Credits") { coordinator.watchCredits() }
                                .focused($action, equals: .cancel)
                        } else {
                            Button("Cancel") { coordinator.cancelAutoplay() }
                                .focused($action, equals: .cancel)
                        }
                    }
                }
                .padding(30)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                .padding(60)
                .defaultFocus($action, .next)
                .onAppear { action = .next }
            } else if coordinator.canSkipIntro {
                Button("Skip Intro", systemImage: "forward.fill") { coordinator.skipIntro() }
                    .focused($action, equals: .skipIntro)
                    .padding(60)
                    .onAppear { action = .skipIntro }
            }
        }
    }
}
