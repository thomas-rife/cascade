import SwiftUI

struct CastCrewSectionView: View {
    let credits: CastCrew
    let service: JellyfinService?

    @State private var showsAllCredits = false

    private var preview: [PersonCredit] {
        let cast = credits.cast.prefix(6)
        return Array(cast) + credits.crew.prefix(6 - cast.count)
    }

    var body: some View {
        let people = preview
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    showsAllCredits = true
                } label: {
                    HStack(spacing: 8) {
                        Text("Cast & Crew")
                            .font(.title2.weight(.semibold))
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                #if os(tvOS)
                .buttonStyle(.bordered)
                #else
                .buttonStyle(.plain)
                #endif
                .accessibilityHint("Opens the full list of credits")
                .accessibilityIdentifier("credits.open")

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: CreditPortraitLayout.spacing) {
                        ForEach(Array(people.enumerated()), id: \.offset) { _, credit in
                            Button {
                                showsAllCredits = true
                            } label: {
                                creditCard(credit)
                            }
                            #if os(tvOS)
                            .buttonStyle(.card)
                            #else
                            .buttonStyle(.plain)
                            #endif
                        }
                    }
                    #if os(tvOS)
                    .padding(.vertical, 16)
                    #endif
                }
                .scrollIndicators(.hidden)
            }
            .sheet(isPresented: $showsAllCredits) {
                CreditsListView(credits: credits, service: service)
            }
        }
    }

    private func creditCard(_ credit: PersonCredit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CreditPortrait(credit: credit, service: service)
                .frame(width: CreditPortraitLayout.cardWidth, height: CreditPortraitLayout.cardWidth * 1.5)

            CreditCaption(credit: credit, lineLimit: 2)
        }
        .frame(width: CreditPortraitLayout.cardWidth, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct CreditsListView: View {
    @Environment(\.dismiss) private var dismiss

    let credits: CastCrew
    let service: JellyfinService?

    var body: some View {
        NavigationStack {
            List {
                if !credits.cast.isEmpty {
                    Section("Cast") {
                        rows(credits.cast)
                    }
                }
                if !credits.crew.isEmpty {
                    Section("Crew") {
                        rows(credits.crew)
                    }
                }
            }
            .navigationTitle("Cast & Crew")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("credits.done")
                }
            }
        }
    }

    private func rows(_ people: [PersonCredit]) -> some View {
        ForEach(Array(people.enumerated()), id: \.offset) { _, credit in
            HStack(spacing: 12) {
                CreditPortrait(credit: credit, service: service)
                    .frame(width: CreditPortraitLayout.rowWidth, height: CreditPortraitLayout.rowWidth * 1.5)
                CreditCaption(credit: credit)
            }
            .accessibilityElement(children: .combine)
            #if os(tvOS)
            .focusable()
            #endif
        }
    }
}

private struct CreditCaption: View {
    let credit: PersonCredit
    var lineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(credit.name)
                .foregroundStyle(.primary)
                .lineLimit(lineLimit)

            if let role = credit.displayRole {
                Text(role)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(lineLimit)
            }
        }
        .font(.subheadline)
    }
}

private enum CreditPortraitLayout {
    #if os(tvOS)
    static let cardWidth: CGFloat = 150
    static let rowWidth: CGFloat = 64
    static let spacing: CGFloat = 32
    #else
    static let cardWidth: CGFloat = 110
    static let rowWidth: CGFloat = 44
    static let spacing: CGFloat = 12
    #endif
}

private struct CreditPortrait: View {
    let credit: PersonCredit
    let service: JellyfinService?

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let url = service?.personPortraitURL(for: credit) {
                    CachedAsyncImage(url: url) { phase in
                        if case let .success(image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Color.secondary.opacity(0.16)
            .overlay {
                Image(systemName: "person.fill")
                    .foregroundStyle(.secondary)
            }
    }
}
