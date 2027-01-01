import Foundation

/// Why the server ended a session, from its `error_description`. The names are the app's own, so they can be logged.
public enum SessionEndReason: String, CaseIterable, Sendable {
    case sessionExpired, refreshTokenExpired, refreshTokenReplayed, invalidRefreshToken, other
}

/// Signals that the current account's OAuth session can no longer be refreshed
/// (a dead/expired refresh token — `invalid_grant`). Retrying is futile in that
/// state, so the app should drop the account and return to the login screen.
public enum SessionExpiry {
    public static func reason(for error: Error) -> SessionEndReason? {
        guard let oauth = error as? OAuthError,
              case .tokenRequestFailed(_, "invalid_grant", let description) = oauth else { return nil }
        switch description {
        case "Session expired": return .sessionExpired
        case "Refresh token expired": return .refreshTokenExpired
        case "Refresh token replayed": return .refreshTokenReplayed
        case "Invalid refresh token": return .invalidRefreshToken
        default: return .other
        }
    }

    /// Posted (no object) when an irrecoverable refresh failure is observed.
    public static let notification = Notification.Name("yoru.sessionExpired")

    /// Posts `notification` and returns true when `error` is an irrecoverable OAuth
    /// refresh failure; otherwise returns false. Safe to call from any error path.
    @discardableResult
    public static func reportIfExpired(_ error: Error) -> Bool {
        guard reason(for: error) != nil else {
            return false
        }
        NotificationCenter.default.post(name: notification, object: nil)
        return true
    }
}
