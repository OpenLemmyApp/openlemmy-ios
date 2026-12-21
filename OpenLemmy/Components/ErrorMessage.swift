import Foundation

extension Error {
    /// The message to show for this error, or nil when there is nothing to show: a request
    /// cancelled because nobody waits for it any more (a row scrolled away, a screen closed)
    /// is not something that went wrong.
    var shownMessage: String? {
        if self is CancellationError || (self as? URLError)?.code == .cancelled { return nil }
        return localizedDescription
    }
}
