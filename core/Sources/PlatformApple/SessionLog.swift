#if canImport(os)
import os
import BlueskyCore

/// Writes session events to the unified log, category `Session`.
public enum SessionLog {
    private static let log = Logger(subsystem: PerfSignpost.subsystem, category: "Session")

    @Sendable public static func record(_ event: SessionEvent) {
        switch event {
        case let .ended(reason, daysSinceSignIn):
            let days = daysSinceSignIn.map { String($0) } ?? "unknown"
            log.notice("Session ended: \(reason.rawValue, privacy: .public), days since sign-in: \(days, privacy: .public)")
        case .renewalNotSaved:
            log.error("Renewed session could not be saved")
        case .renewalSaved:
            log.notice("Renewed session saved after an earlier failure")
        }
    }
}
#endif
