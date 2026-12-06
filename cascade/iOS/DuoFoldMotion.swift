import SwiftUI

private nonisolated struct DuoFoldOffsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private extension EnvironmentValues {
    nonisolated var duoFoldOffset: CGFloat {
        get { self[DuoFoldOffsetKey.self] }
        set { self[DuoFoldOffsetKey.self] = newValue }
    }
}

struct DuoFoldMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounce = 0

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *), !reduceMotion {
            content
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: bounce) { content, offset in
                    content.environment(\.duoFoldOffset, offset)
                } keyframes: { _ in
                    SpringKeyframe(12, duration: 0.17, spring: .snappy(duration: 0.24))
                    SpringKeyframe(0, duration: 0.40, spring: .bouncy)
                }
                .onHingeChange { previous, current in
                    guard let previousStatus = previous.hinge?.status,
                          previousStatus != .partiallyOpen,
                          current.hinge?.status == .partiallyOpen else { return }
                    bounce += 1
                }
        } else {
            content
        }
    }

    nonisolated static func verticalCrease(in geometry: GeometryProxy) -> CGRect? {
        guard #available(iOS 27.1, *) else { return nil }

        let width = geometry.size.width
        return geometry.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed)
            .map(\.frame)
            .first { $0.height > $0.width && $0.midX > 0 && $0.midX < width }
    }
}

struct DuoFoldDisplacement: ViewModifier {
    @Environment(\.duoFoldOffset) private var offset
    let direction: CGFloat

    func body(content: Content) -> some View {
        // Keep the rebound on the same side of the crease.
        content.offset(x: max(0, offset) * direction)
    }
}

