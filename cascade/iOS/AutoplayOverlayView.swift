//
//  AutoplayOverlayView.swift
//  cascade
//
//  Compact in-player overlay shown during a valid autoplay countdown.
//  Both buttons invoke the same shared coordinator operations the countdown
//  and end-of-playback flow use; nothing here creates an independent timer.
//

import SwiftUI
import JellyfinAPI

struct AutoplayOverlayView: View {
    let coordinator: EpisodeAutoplayCoordinator
    let nextEpisode: BaseItemDto
    let remainingSeconds: TimeInterval
    var isCredits = false

    private var seconds: Int {
        max(Int(remainingSeconds.rounded(.up)), 0)
    }

    private var label: String? {
        let title = nextEpisode.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let season = nextEpisode.parentIndexNumber
        let episode = nextEpisode.indexNumber

        if let season, let episode {
            let prefix = "S\(season) E\(episode)"
            if let title, !title.isEmpty {
                return "\(prefix) • \(title)"
            }
            return prefix
        }
        if let episode {
            let prefix = "E\(episode)"
            if let title, !title.isEmpty {
                return "\(prefix) • \(title)"
            }
            return prefix
        }
        return (title?.isEmpty == false) ? title : nil
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if let label {
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
                    .lineLimit(2)
            }

            HStack(spacing: 10) {
                Button {
                    coordinator.advanceNow()
                } label: {
                    Text("Next Episode (\(seconds))")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Color.white, in: Capsule())
                .foregroundStyle(.black)

                Button {
                    if isCredits {
                        coordinator.watchCredits()
                    } else {
                        coordinator.cancelAutoplay()
                    }
                } label: {
                    Text(isCredits ? "Watch Credits" : "Cancel")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.black.opacity(0.55), in: Capsule())
                .foregroundStyle(.white)
                .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
            }
        }
        .padding(16)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
    }
}
