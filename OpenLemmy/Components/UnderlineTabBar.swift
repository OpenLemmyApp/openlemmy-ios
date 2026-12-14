import SwiftUI

/// Tabs drawn as words with a sliding underline, as on profiles and community pages.
struct UnderlineTabBar<Tab: Hashable & CaseIterable>: View where Tab.AllCases: RandomAccessCollection {
    @Binding var selection: Tab
    let title: (Tab) -> LocalizedStringKey
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(Tab.allCases), id: \.self) { tab in
                Button {
                    withAnimation(.snappy) { selection = tab }
                } label: {
                    VStack(spacing: 8) {
                        Text(title(tab))
                            .font(.headline)
                            .foregroundStyle(selection == tab ? .primary : .secondary)
                        ZStack {
                            Capsule().fill(.clear).frame(height: 3)
                            if selection == tab {
                                Capsule().fill(Color.accentColor).frame(width: 56, height: 3)
                                    .matchedGeometryEffect(id: "underline", in: underline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) { HairLine() }
    }
}

/// A horizontal separator. `Divider` turns vertical inside an HStack's overlay.
struct HairLine: View {
    var body: some View {
        Rectangle().fill(Color(.separator)).frame(height: 1 / 3)
    }
}
