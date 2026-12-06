import SwiftUI

struct AboutSection: View {
    let overview: String?

    @Binding var isExpanded: Bool
    @State private var isTruncated = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("About")
                    .font(.title3.bold())

                Spacer()

                if isTruncated {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Show Less" : "Read More")
                }
            }

            MeasuredOverview(
                text: overview.flatMap { $0.isEmpty ? nil : $0 } ?? "No description available.",
                isExpanded: isExpanded,
                isTruncated: $isTruncated
            )
        }
    }
}

struct MeasuredOverview: View {
    let text: String
    let isExpanded: Bool
    var lineSpacing: CGFloat = 0
    @Binding var isTruncated: Bool

    @State private var collapsedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    var body: some View {
        description(lineLimit: isExpanded ? nil : 2)
            .background {
                description(lineLimit: 2)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        collapsedHeight = $0
                        updateTruncation()
                    }
                    .hidden()
            }
            .background {
                description(lineLimit: nil)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        fullHeight = $0
                        updateTruncation()
                    }
                    .hidden()
            }
    }

    private func updateTruncation() {
        let truncated = collapsedHeight > 0 && fullHeight > collapsedHeight + 1
        if isTruncated != truncated { isTruncated = truncated }
    }

    private func description(lineLimit: Int?) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineSpacing(lineSpacing)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
