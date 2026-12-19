import SwiftUI
import OpenLemmyKit

/// A plain text editor with a Write / Preview switch, used for comments and post bodies.
struct MarkdownEditor: View {
    @Binding var text: String
    let placeholder: LocalizedStringKey
    var minHeight: CGFloat = 160
    @FocusState.Binding var isFocused: Bool

    @Environment(AppModel.self) private var app
    @State private var isPreviewing = false
    @State private var isPickingEmoji = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Mode", selection: $isPreviewing) {
                    Text("Write").tag(false)
                    Text("Preview").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if !app.customEmojis.isEmpty, !isPreviewing {
                    Button {
                        isPickingEmoji = true
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Insert a custom emoji")
                }
            }

            if isPreviewing {
                Group {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Nothing to preview yet.").foregroundStyle(.secondary)
                    } else {
                        MarkdownView(text)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            } else {
                // No `selection:` binding: with it, iOS 26 drops letters when typing fast
                // (seen in the simulator: "one two three four five" arrived as "one two thr").
                TextEditor(text: $text)
                    .focused($isFocused)
                    .frame(minHeight: minHeight)
                    .scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(placeholder)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .onChange(of: isPreviewing) { _, previewing in
            if !previewing { isFocused = true }
        }
        .task { await app.loadCustomEmojis() }
        .sheet(isPresented: $isPickingEmoji) {
            EmojiPicker(emojis: app.customEmojis) { insert($0.markdown) }
                .presentationDetents([.medium, .large])
        }
    }

    /// Adds the text at the end.
    private func insert(_ snippet: String) {
        let gap = text.isEmpty || text.hasSuffix(" ") || text.hasSuffix("\n") ? "" : " "
        text += gap + snippet
        isFocused = true
    }
}

/// The instance's custom emojis, by category, with a filter.
struct EmojiPicker: View {
    let emojis: [CustomEmoji]
    let onPick: (CustomEmoji) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    private var shown: [CustomEmoji] {
        let term = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return emojis }
        return emojis.filter { emoji in
            emoji.shortcode.lowercased().contains(term) || emoji.keywords.contains { $0.lowercased().contains(term) }
        }
    }

    private var categories: [(String, [CustomEmoji])] {
        Dictionary(grouping: shown, by: \.category)
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(categories, id: \.0) { category, emojis in
                        if !category.isEmpty {
                            Text(category).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 12) {
                            ForEach(emojis) { emoji in
                                Button {
                                    onPick(emoji)
                                    dismiss()
                                } label: {
                                    VStack(spacing: 4) {
                                        RemoteImage(url: emoji.imageURL, maxSize: 64) { image in
                                            image.resizable().scaledToFit()
                                        } placeholder: {
                                            Color(.secondarySystemBackground)
                                        }
                                        .frame(width: 36, height: 36)
                                        Text(emoji.shortcode).font(.caption2).lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(emoji.altText)
                            }
                        }
                    }
                    if shown.isEmpty {
                        ContentUnavailableView.search(text: filter)
                    }
                }
                .padding()
            }
            .searchable(text: $filter, prompt: "Find an emoji")
            .navigationTitle("Emojis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Says the composer picked up a draft, with a way to start over instead.
struct DraftRestoredNote: View {
    let onStartOver: () -> Void

    var body: some View {
        HStack {
            Label("Draft restored", systemImage: "doc.text")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Start over", role: .destructive, action: onStartOver)
                .font(.footnote)
        }
    }
}
