import SwiftUI
import OpenLemmyKit

/// Shows Lemmy Markdown: paragraphs, quotes, lists, code, spoilers and images.
struct MarkdownView: View {
    private let blocks: [MarkdownBlock]
    var font: Font = .body
    /// False for chat bubbles, which should be only as wide as their text.
    var fillsWidth = true

    init(_ text: String, font: Font = .body, fillsWidth: Bool = true) {
        self.blocks = Markdown.blocks(from: text)
        self.font = font
        self.fillsWidth = fillsWidth
    }

    init(blocks: [MarkdownBlock], font: Font = .body) {
        self.blocks = blocks
        self.font = font
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block, font: font)
            }
        }
        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
    }
}

private struct BlockView: View {
    let block: MarkdownBlock
    let font: Font

    @Environment(AppModel.self) private var app
    @Environment(\.imageOpener) private var imageOpener

    var body: some View {
        switch block {
        case let .paragraph(text):
            Text(text.markdown)
                .font(font)
                .fixedSize(horizontal: false, vertical: true)

        case let .heading(level, text):
            Text(text.markdown)
                .font(level <= 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
                .fixedSize(horizontal: false, vertical: true)

        case let .quote(blocks):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 3)
                MarkdownView(blocks: blocks, font: font)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

        case let .list(ordered, start, items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ordered ? "\(start + offset)." : "•")
                            .font(font.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(item.markdown)
                            .font(font)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case let .code(_, text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

        case let .spoiler(title, blocks):
            SpoilerView(title: title, blocks: blocks, font: font)

        case let .image(url, alt):
            RemoteImage(url: url, maxSize: 700, animated: app.display.playsAnimations) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                        .opensFullScreen(url, altText: alt.isEmpty ? nil : alt, opener: imageOpener)
                } else if phase.error != nil {
                    Link(alt.isEmpty ? url.absoluteString : alt, destination: url)
                        .font(font)
                } else {
                    Color(.secondarySystemBackground).frame(height: 120)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 360, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(alt.isEmpty ? String(localized: "Image") : alt)

        case .rule:
            Divider()
        }
    }
}

private struct SpoilerView: View {
    let title: String
    let blocks: [MarkdownBlock]
    let font: Font
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { isOpen.toggle() }
            } label: {
                Label(title, systemImage: isOpen ? "chevron.down" : "chevron.right")
                    .font(font.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.borderless)
            if isOpen {
                MarkdownView(blocks: blocks, font: font)
                    .padding(.leading, 8)
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }
}
