import SwiftUI
import UIKit

extension View {
    /// For a field that wraps on screen but holds one line, like a summary: Return ends
    /// editing instead of adding a line break, and pasted line breaks become spaces.
    func keepsOneLine(_ text: Binding<String>) -> some View {
        submitLabel(.done)
            .onChange(of: text.wrappedValue) { _, new in
                guard new.contains(where: \.isNewline) else { return }
                text.wrappedValue = new.oneLine
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
    }
}

extension String {
    /// The lines joined with spaces, empty ones left out.
    var oneLine: String {
        components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
