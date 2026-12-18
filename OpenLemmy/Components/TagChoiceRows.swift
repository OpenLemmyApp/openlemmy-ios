import SwiftUI
import OpenLemmyKit

/// One row per community tag, each switched on or off by a tap. Goes inside a `Section`.
struct TagChoiceRows: View {
    let tags: [PostTag]
    @Binding var chosen: Set<Int>

    var body: some View {
        ForEach(tags) { tag in
            let isOn = chosen.contains(tag.id)
            Button {
                if isOn { chosen.remove(tag.id) } else { chosen.insert(tag.id) }
            } label: {
                HStack {
                    Circle().fill(tag.tint).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag.shownName)
                        if let summary = tag.summary {
                            Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer()
                    if isOn {
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}

extension Collection where Element == PostTag {
    /// The chosen ids in the order the community lists its tags.
    func ids(in chosen: Set<Int>) -> [Int] { map(\.id).filter(chosen.contains) }
}
