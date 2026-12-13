import SwiftUI

/// A plain text editor with a Write / Preview switch, used for comments and post bodies.
struct MarkdownEditor: View {
    @Binding var text: String
    let placeholder: LocalizedStringKey
    var minHeight: CGFloat = 160
    @FocusState.Binding var isFocused: Bool

    @State private var isPreviewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Mode", selection: $isPreviewing) {
                Text("Write").tag(false)
                Text("Preview").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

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
    }
}
