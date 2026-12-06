import SwiftUI
import JellyfinAPI

private enum LibrarySortOrder: String, CaseIterable, Identifiable {
    case recentlyAdded = "Recently Added"
    case alphabetical = "Alphabetical"
    case releaseYear = "Release Year"

    var id: Self { self }

    struct Section: Identifiable {
        let title: String
        let items: [BaseItemDto]

        var id: String { title }
    }

    func sections(for items: [BaseItemDto]) -> [Section] {
        guard !items.isEmpty else { return [] }

        switch self {
        case .recentlyAdded:
            return [Section(title: "", items: items)]
        case .alphabetical:
            let groups = Dictionary(grouping: items) { item -> String in
                let title = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let initial = title?.folding(options: .diacriticInsensitive, locale: .current).first,
                      initial.isLetter else { return "#" }
                return initial.uppercased()
            }

            return groups.keys.sorted { $0.localizedCompare($1) == .orderedAscending }.map { title in
                Section(title: title, items: groups[title, default: []].sorted(by: titlePrecedes))
            }
        case .releaseYear:
            let groups = Dictionary(grouping: items, by: \.productionYear)
            return groups.keys.sorted { ($0 ?? Int.min) > ($1 ?? Int.min) }.map { year in
                Section(
                    title: year.map(String.init) ?? "Unknown Year",
                    items: groups[year, default: []].sorted(by: titlePrecedes)
                )
            }
        }
    }

    private func titlePrecedes(_ lhs: BaseItemDto, _ rhs: BaseItemDto) -> Bool {
        let lhsTitle = lhs.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Untitled"
        let rhsTitle = rhs.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Untitled"
        return lhsTitle.localizedStandardCompare(rhsTitle) == .orderedAscending
    }
}

/// Which part of the library to show. Downloaded will join Favorites here.
private enum LibraryCollection: Hashable {
    case all
    case favorites
}

struct LibraryPosterView<Poster: View>: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @State private var sortOrder: LibrarySortOrder = .recentlyAdded
    @State private var collection: LibraryCollection = .all
    @State private var genre: String?
    @State private var watchStatus: WatchStatusFilter?
    @State private var viewportWidth: CGFloat = 0

    let title: String
    let emptyMessage: String
    let items: [BaseItemDto]
    @ObservedObject var homeStore: HomeStore
    @ViewBuilder let poster: (BaseItemDto) -> Poster

    var body: some View {
        NavigationStack {
            Group {
                if homeStore.isLoading {
                    ProgressView("Loading \(title.lowercased())...")
                } else {
                    library
                        .refreshable {
                            homeStore.reset()
                            await homeStore.load(using: sessionStore)
                        }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Show", selection: $collection) {
                            Section {
                                Label("All \(title)", systemImage: "square.grid.2x2").tag(LibraryCollection.all)
                            }
                            Section {
                                Label("Favorites", systemImage: "star").tag(LibraryCollection.favorites)
                            }
                        }

                        Section {
                            // Picking the checked status again clears it, so both show.
                            ForEach(WatchStatusFilter.allCases) { status in
                                Toggle(isOn: Binding(
                                    get: { watchStatus == status },
                                    set: { watchStatus = $0 ? status : nil }
                                )) {
                                    Label(status.rawValue, systemImage: status.systemImage)
                                }
                            }
                        }

                        Section {
                            Picker(selection: $genre) {
                                Text("All Genres").tag(nil as String?)
                                ForEach(genres, id: \.self) { genre in
                                    Text(genre).tag(genre as String?)
                                }
                            } label: {
                                Label("Genre", systemImage: "theatermasks")
                                Text(genre ?? "All Genres")
                            }
                            .pickerStyle(.menu)
                            .disabled(genres.isEmpty)
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .symbolVariant(isFiltering ? .circle.fill : .none)
                    }
                    .accessibilityLabel("Filter")
                    .accessibilityValue(filterMenuSummary)

                    Menu {
                        Picker("Sort By", selection: $sortOrder) {
                            ForEach(LibrarySortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort")
                    .accessibilityValue(sortOrder.rawValue)
                }
            }
        }
        .task(id: sessionStore.activeAccount?.userID) {
            await homeStore.load(using: sessionStore)
        }
    }

    private var isFiltering: Bool {
        collection != .all || genre != nil || watchStatus != nil
    }

    private var filterMenuSummary: String {
        [collection == .favorites ? "Favorites" : "All \(title)", watchStatus?.rawValue, genre]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private var emptyText: String {
        guard !items.isEmpty, isFiltering else { return emptyMessage }
        return collection == .favorites && genre == nil && watchStatus == nil
            ? "No favorites yet. Tap ☆ on a \(title == "Shows" ? "show" : "movie") to add it."
            : "Nothing matches these filters."
    }

    private var genres: [String] {
        Set(items.flatMap { $0.genres ?? [] })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var filteredItems: [BaseItemDto] {
        items.filter { item in
            (collection == .all || item.userData?.isFavorite == true)
                && (genre.map { item.genres?.contains($0) == true } ?? true)
                && (watchStatus?.matches(item) ?? true)
        }
    }

    private var library: some View {
        let sections = sortOrder.sections(for: filteredItems)

        return ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if sections.isEmpty {
                        Text(emptyText)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, PosterStyle.horizontalPadding)
                    }

                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            if !section.title.isEmpty {
                                Text(section.title)
                                    .font(.title3.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                    .id(section.title)
                            }

                            LazyVGrid(columns: PosterStyle.gridColumns(in: viewportWidth), spacing: PosterStyle.verticalSpacing) {
                                ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                                    poster(item)
                                }
                            }
                        }
                        .padding(.horizontal, PosterStyle.horizontalPadding)
                    }

                    if let errorMessage = homeStore.errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .padding(.horizontal, PosterStyle.horizontalPadding)
                    }
                }
                // Full width even when only a short message shows, so it stays left-aligned
                // and the scroll view's width doesn't change as filters empty the grid.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
            .overlay(alignment: .trailing) {
                if sortOrder == .alphabetical, sections.count > 1 {
                    letterIndex(sections.map(\.title), scroll: scroll)
                }
            }
        }
    }

    private func letterIndex(_ letters: [String], scroll: ScrollViewProxy) -> some View {
        GeometryReader { geometry in
            let rowHeight = min(24, max(1, (geometry.size.height - 12) / CGFloat(letters.count)))

            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scroll.scrollTo(letter, anchor: .top)
                        }
                    } label: {
                        Text(letter)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: rowHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Jump to \(letter)")
                }
            }
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .frame(height: geometry.size.height)
        }
        .frame(width: 32)
        .padding(.trailing, 6)
    }
}
