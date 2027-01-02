/// What happened to a stored session, without tokens, DIDs, handles or server text, so that it can be logged.
public enum SessionEvent: Equatable, Sendable {
    /// The server refused the refresh token. Counts whole days; nil when the sign-in date is unknown.
    case ended(SessionEndReason, daysSinceSignIn: Int?)
    /// Unless a retry stores them before the app ends, the next launch will send a used refresh token.
    case renewalNotSaved
    /// Tokens that could not be stored at first were stored later.
    case renewalSaved
}
