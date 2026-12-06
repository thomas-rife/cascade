import SwiftUI

/// Uses the same poster and information placement for movie and show details.
struct MediaDetailLayout<Poster: View, Details: View>: View {
    let posterAccessibilityID: String
    var compactPosterHeight: CGFloat?
    @ViewBuilder let poster: () -> Poster
    @ViewBuilder let details: () -> Details

    @Environment(\.layoutDirection) private var layoutDirection

    private let padding: CGFloat = 16
    private let topBleedHeight: CGFloat = 220
    private let topEdgeFeather: CGFloat = 14
    private let minimumPaneWidth: CGFloat = 270

    var body: some View {
        GeometryReader { geometry in
            let columns = columns(in: geometry)

            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                if let columns {
                    wideContent(columns: columns, height: geometry.size.height)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            posterContainer(topInset: statusBarInset(fallback: geometry.safeAreaInsets.top), width: geometry.size.width)
                            details()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, padding)
                        }
                        .padding(.bottom, padding)
                    }
                    .ignoresSafeArea(edges: .top)
                    // The dimmed artwork strip already sits under the status bar; the system's edge
                    // blur would wash it out in light mode.
                    .scrollEdgeEffectHidden(true, for: .top)
                }
            }
            .toolbarBackground(columns == nil ? .hidden : .automatic, for: .navigationBar)
            // The strip over the artwork is always dimmed, so keep the status bar and buttons light on it.
            .toolbarColorScheme(columns == nil ? .dark : nil, for: .navigationBar)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var compactPosterBackground: some View {
        let background = Rectangle()
            .fill(Color.secondary.opacity(0.12))
            .frame(maxWidth: .infinity)

        if let compactPosterHeight {
            background.frame(height: compactPosterHeight)
        } else {
            background.aspectRatio(PosterStyle.posterAspectRatio, contentMode: .fit)
        }
    }

    /// The window's own top inset (status bar or Dynamic Island). The view's safe area also
    /// counts the navigation bar on pushed pages, which would push the poster too far down.
    private func statusBarInset(fallback: CGFloat) -> CGFloat {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        guard let inset = window?.safeAreaInsets.top else { return fallback }
        return min(inset, fallback)
    }

    /// The poster starts below the Dynamic Island so its top isn't hidden. A mirrored,
    /// blurred extension of the artwork fills the strip above it, so it still reaches the top edge.
    private func posterContainer(topInset: CGFloat, width: CGFloat) -> some View {
        let extensionHeight = topInset + topBleedHeight
        return compactPosterBackground
            .overlay {
                ZStack {
                    poster()
                    softenedTopEdge
                }
            }
            .clipped()
            .overlay(alignment: .top) {
                topExtension(height: extensionHeight, width: width)
                    .offset(y: -extensionHeight)
            }
            .overlay(alignment: .top) {
                topScrim(height: extensionHeight)
                    .offset(y: -extensionHeight)
            }
            .padding(.top, topInset)
    }

    /// The poster blurred and faded in over its top few points, so its edge blends into the
    /// blurred extension above instead of meeting it at a hard line.
    private var softenedTopEdge: some View {
        poster()
            .blur(radius: 18, opaque: true)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: topEdgeFeather)
                    Spacer(minLength: 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// One dim layer over the whole blurred strip, so the part revealed by pulling down matches
    /// the part behind the status bar, then fading out over the poster's top for the buttons.
    private func topScrim(height: CGFloat) -> some View {
        let dim = Color.black.opacity(0.5)
        return VStack(spacing: 0) {
            dim.frame(height: height)
            LinearGradient(colors: [dim, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The top of the poster flipped upward and blurred, so the artwork appears to continue
    /// behind the status bar and when pulling down to overscroll.
    private func topExtension(height: CGFloat, width: CGFloat) -> some View {
        let posterHeight = compactPosterHeight ?? width / PosterStyle.posterAspectRatio
        return poster()
            .frame(width: width, height: posterHeight)
            .clipped()
            .scaleEffect(x: 1, y: -1, anchor: .center)
            .frame(width: width, height: height, alignment: .bottom)
            .clipped()
            .blur(radius: 18, opaque: true)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func wideContent(columns: Columns, height: CGFloat) -> some View {
        let aspectRatio = PosterStyle.posterAspectRatio
        let posterWidth = max(0, min(columns.left - 2 * padding, (height - 2 * padding) * aspectRatio))

        return HStack(alignment: .top, spacing: columns.gap) {
            Color.secondary.opacity(0.12)
                .overlay { poster() }
                .frame(width: posterWidth, height: posterWidth / aspectRatio)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier(posterAccessibilityID)
                .padding(.top, padding)
                .frame(width: columns.left)
                .environment(\.layoutDirection, layoutDirection)

            ScrollView {
                details()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(padding)
            }
            .frame(width: columns.right)
            .environment(\.layoutDirection, layoutDirection)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private struct Columns {
        let left: CGFloat
        let right: CGFloat
        let gap: CGFloat
    }

    private func columns(in geometry: GeometryProxy) -> Columns? {
        let width = geometry.size.width
        var left = width / 2
        var rightStart = left

        if let crease = verticalCrease(in: geometry) {
            left = crease.minX
            rightStart = crease.maxX
        }

        let right = width - rightStart
        guard left >= minimumPaneWidth, right >= minimumPaneWidth else { return nil }
        return Columns(left: left, right: right, gap: rightStart - left)
    }

    /// The screen division on a dual-screen device, so neither pane sits under it.
    private func verticalCrease(in geometry: GeometryProxy) -> CGRect? {
        guard #available(iOS 27.1, *) else { return nil }

        let width = geometry.size.width
        return geometry.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed)
            .map(\.frame)
            .first { $0.height > $0.width && $0.midX > 0 && $0.midX < width }
    }
}
