import JellyfinAPI
import SwiftUI

/// A caption such as the year or runtime, with a small checkmark after it once the item is
/// watched, like Podcasts marks played episodes. It keeps the artwork itself clean.
struct WatchedCaption: View {
    let text: String?
    let isPlayed: Bool

    var body: some View {
        if text != nil || isPlayed {
            HStack(spacing: 4) {
                if let text {
                    Text(text)
                }
                if isPlayed {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .accessibilityLabel("Watched")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// Narrows a library to watched or unwatched items; nil shows both.
enum WatchStatusFilter: String, CaseIterable, Identifiable {
    case unwatched = "Unwatched"
    case watched = "Watched"

    var id: Self { self }

    var systemImage: String {
        self == .watched ? "checkmark.circle" : "circle"
    }

    func matches(_ item: BaseItemDto) -> Bool {
        (item.userData?.isPlayed == true) == (self == .watched)
    }
}
