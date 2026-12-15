/// What Lemmy accepts as a password. Both API versions check the same length.
public enum PasswordRules {
    public static let length = 10...60

    public static func isValidLength(_ password: String) -> Bool {
        // The server counts Unicode scalars, not the characters a person sees.
        length.contains(password.unicodeScalars.count)
    }
}
