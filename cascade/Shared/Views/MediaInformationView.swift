import JellyfinAPI
import SwiftUI

struct MediaInformationView: View {
    let item: BaseItemDto
    let details: BaseItemDto?
    let yearLabel: String

    var body: some View {
        let rows = informationRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Information")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.label)
                            .font(.subheadline.weight(.medium))
                        Text(row.value)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var informationRows: [Row] {
        let detailStudios = details?.studioNames ?? []
        let studios = detailStudios.isEmpty ? item.studioNames : detailStudios
        let detailRegions = details?.originRegions ?? []
        let regions = detailRegions.isEmpty ? item.originRegions : detailRegions

        let values: [(String, String?)] = [
            (studios.count == 1 ? "Studio" : "Studios", studios.joined(separator: ", ")),
            ("Premiere Date", (details?.premiereDate ?? item.premiereDate)?.formatted(date: .abbreviated, time: .omitted)),
            ("Official Rating", details?.officialRating ?? item.officialRating),
            ("Audience Rating", (details?.communityRating ?? item.communityRating).map { String(format: "%.1f", $0) }),
            ("Critic Rating", (details?.criticRating ?? item.criticRating).map { String(format: "%.1f", $0) }),
            ("Region", regions.joined(separator: ", "))
        ]

        return values.compactMap { label, value in
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return Row(label: label, value: value)
        }
    }

    private struct Row: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }
}
