import SwiftUI
import OpenLemmyKit

/// The color a community gave a tag, from Lemmy's ten.
extension PostTag {
    var tint: Color {
        switch colorIndex {
        case 1: .red
        case 2: .orange
        case 3: .yellow
        case 4: .green
        case 5: .mint
        case 6: .teal
        case 7: .blue
        case 8: .indigo
        case 9: .purple
        case 10: .pink
        default: .secondary
        }
    }
}

/// A post's tags, as small colored labels under its title.
struct PostTagList: View {
    let tags: [PostTag]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags) { tag in
                Text(tag.shownName)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(tag.tint)
                    .background(tag.tint.opacity(0.15), in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Tags: \(tags.map(\.shownName).joined(separator: ", "))"))
    }
}

/// Above a community's posts: show all, or only posts with one tag.
struct TagFilterBar: View {
    let tags: [PostTag]
    let selected: Int?
    let onSelect: (Int?) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(String(localized: "All posts"), tint: .primary, isOn: selected == nil) { onSelect(nil) }
                ForEach(tags) { tag in
                    chip(tag.shownName, tint: tag.tint, isOn: selected == tag.id) {
                        onSelect(selected == tag.id ? nil : tag.id)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
        .buttonStyle(.borderless)
    }

    private func chip(_ title: String, tint: Color, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isOn ? Color(.systemBackground) : tint)
                .background(isOn ? tint : tint.opacity(0.12), in: Capsule())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays its children out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
