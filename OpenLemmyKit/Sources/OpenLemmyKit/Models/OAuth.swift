import CryptoKit
import Foundation

/// A sign-in service an instance offers ("Sign in with …"), Lemmy 1.0 and later.
public struct OAuthProvider: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    /// Always https: the app refuses to open anything else.
    public let authorizationEndpoint: URL
    public let clientID: String
    public let scopes: String
    public let usesPKCE: Bool

    public init(id: Int, name: String, authorizationEndpoint: URL, clientID: String, scopes: String, usesPKCE: Bool) {
        self.id = id
        self.name = name
        self.authorizationEndpoint = authorizationEndpoint
        self.clientID = clientID
        self.scopes = scopes
        self.usesPKCE = usesPKCE
    }
}

/// One trip to a sign-in service and back. Make a new one for every try: the service
/// accepts each code once, and `state` ties the answer to this trip only.
public struct OAuthAttempt: Sendable, Hashable, Identifiable {
    public let provider: OAuthProvider
    /// Where the service sends the browser back. Lemmy accepts only its own
    /// `/oauth/callback`, so the app watches for this address and never loads it.
    public let redirectURI: URL
    public let state: String
    public let codeVerifier: String?

    public var id: String { state }

    init(provider: OAuthProvider, redirectURI: URL) {
        self.provider = provider
        self.redirectURI = redirectURI
        state = Self.randomToken()
        codeVerifier = provider.usesPKCE ? Self.randomToken() : nil
    }

    /// The service's sign-in page for this trip.
    public var authorizationURL: URL {
        var items = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: provider.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI.absoluteString),
            URLQueryItem(name: "scope", value: provider.scopes),
            URLQueryItem(name: "state", value: state),
        ]
        if let codeVerifier {
            items.append(URLQueryItem(name: "code_challenge", value: Self.challenge(for: codeVerifier)))
            items.append(URLQueryItem(name: "code_challenge_method", value: "S256"))
        }
        var components = URLComponents(url: provider.authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = (components.queryItems ?? []) + items
        return components.url!
    }

    public enum Answer: Equatable, Sendable {
        /// Not the way back: let the page load.
        case notRedirect
        case code(String)
        /// The service said no, or the answer was not meant for this trip.
        case failed(String?)
    }

    /// Reads where the browser is about to go.
    public func answer(for url: URL) -> Answer {
        guard url.scheme?.lowercased() == redirectURI.scheme?.lowercased(),
              url.host()?.lowercased() == redirectURI.host()?.lowercased(),
              url.port == redirectURI.port,
              url.path() == redirectURI.path() else { return .notRedirect }
        // Form encoding: services write a space as "+", and a real "+" as %2B.
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        components?.percentEncodedQuery = query
        let items = components?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { return .failed(nil) }
        if let error = value("error") { return .failed(value("error_description") ?? error) }
        guard let code = value("code"), !code.isEmpty else { return .failed(nil) }
        return .code(code)
    }

    /// 32 random bytes from the system's secure source, as 43 URL-safe characters.
    static func randomToken() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return base64URL(Data(bytes))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// What goes to the instance after the trip. A new account needs a name, and an answer
/// where the instance reviews sign-ups; Lemmy says so only after a first try, which uses
/// up the code, so the app asks and makes a new trip.
public struct OAuthSignIn: Sendable {
    public var attempt: OAuthAttempt
    public var code: String
    public var username: String?
    public var answer: String?
    public var totp: String?

    public init(attempt: OAuthAttempt, code: String, username: String? = nil, answer: String? = nil, totp: String? = nil) {
        self.attempt = attempt
        self.code = code
        self.username = username
        self.answer = answer
        self.totp = totp
    }
}
