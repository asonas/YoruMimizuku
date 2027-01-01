/// What happened to a stored session, without tokens, DIDs, handles or server text, so that it can be logged.
public enum SessionEvent: Equatable, Sendable {
    /// The server refused the refresh token. Counts whole days; nil when the sign-in date is unknown.
    case ended(SessionEndReason, daysSinceSignIn: Int?)
    /// Renewed tokens could not be stored, so the next launch will send a used refresh token.
    case renewalNotSaved
}
