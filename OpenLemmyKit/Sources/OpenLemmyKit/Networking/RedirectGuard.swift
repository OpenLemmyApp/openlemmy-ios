import Foundation

/// Stops requests from following redirects to another host or to plain HTTP.
///
/// Requests to an instance carry the user's login token. If a server (or something in
/// between) answered with a redirect to a different host, following it could hand that
/// token to a stranger. Such redirects are refused and surface as an HTTP error instead.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = RedirectGuard()

    static func allows(from original: URL?, to target: URL?) -> Bool {
        guard let original, let target,
              OnionAddress.isSecureScheme(target), target.scheme?.lowercased() == original.scheme?.lowercased(),
              let from = original.host()?.lowercased(),
              let to = target.host()?.lowercased() else { return false }
        return from == to && original.port == target.port
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        Self.allows(from: task.originalRequest?.url, to: request.url) ? request : nil
    }
}
