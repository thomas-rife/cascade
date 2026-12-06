//
//  MainTabView.swift
//  cascade
//
//  Created by Thomas Rife on 5/31/26.
//

import SwiftUI
import UIKit

enum MainTab: Hashable {
    case home, movies, shows, search
}

struct MainTabView: View {
    @StateObject private var homeStore = HomeStore()
    @State private var selection: MainTab = .home
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(homeStore: homeStore)
            }

            Tab("Movies", systemImage: "film.stack", value: .movies) {
                MoviesView(homeStore: homeStore)
            }

            Tab("Shows", systemImage: "tv", value: .shows) {
                ShowsView(homeStore: homeStore)
            }

            Tab(value: .search, role: .search) {
                SearchView(homeStore: homeStore, isSearchFocused: $isSearchFocused)
            }
        }
        .background {
            // Like Apple Music: tapping Search opens the page, holding it opens the keyboard too.
            SearchTabLongPress {
                selection = .search
                // Focus once the search page is on screen, or the field ignores it.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    isSearchFocused = true
                }
            }
        }
    }
}

/// Adds a long press to the tab bar that fires only on the search tab's button.
/// SwiftUI has no gesture hook for tab items, so this reaches the UITabBar the TabView hosts.
struct SearchTabLongPress: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        context.coordinator.action = action
    }

    final class InstallerView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // The tab bar is added after this view, so look once layout has run.
            DispatchQueue.main.async { [weak self] in self?.install() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            install()
        }

        private func install() {
            guard let coordinator, coordinator.tabBar == nil, let window else { return }
            guard let tabBar = window.firstDescendant(of: UITabBar.self) else { return }
            let recognizer = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handle(_:)))
            recognizer.minimumPressDuration = 0.4
            // Taps and the tab bar's own touches still go through.
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = coordinator
            tabBar.addGestureRecognizer(recognizer)
            coordinator.tabBar = tabBar
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        weak var tabBar: UITabBar?

        @objc func handle(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let tabBar else { return }
            if Self.isOnSearchButton(recognizer.location(in: tabBar), in: tabBar) {
                action()
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        /// Search is the last tab, so its button is the one nearest the trailing edge
        /// (leading in right-to-left layouts), whether it shows in the bar or as its own circle.
        static func isOnSearchButton(_ point: CGPoint, in tabBar: UITabBar) -> Bool {
            let frames = tabBar.visibleControls().map { $0.convert($0.bounds, to: tabBar) }
            let isRightToLeft = tabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let search = isRightToLeft
                ? frames.min { $0.minX < $1.minX }
                : frames.max { $0.maxX < $1.maxX }
            return search?.insetBy(dx: -4, dy: -8).contains(point) ?? false
        }
    }
}

private extension UIView {
    func visibleControls() -> [UIControl] {
        subviews.flatMap { subview -> [UIControl] in
            guard !subview.isHidden, subview.alpha > 0.01 else { return [] }
            return (subview is UIControl ? [subview as! UIControl] : []) + subview.visibleControls()
        }
    }

    func firstDescendant<T: UIView>(of type: T.Type) -> T? {
        for subview in subviews {
            if let match = subview as? T ?? subview.firstDescendant(of: type) {
                return match
            }
        }
        return nil
    }
}

#Preview {
    MainTabView()
        .environmentObject(SessionStore())
        .environmentObject(SettingsStore())
}
