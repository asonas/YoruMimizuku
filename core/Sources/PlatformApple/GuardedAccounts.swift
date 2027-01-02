import BlueskyCore

#if os(macOS) || os(iOS)
/// Apps create their accounts only here so neither the guard nor the log can be omitted.
/// Keep this object for the app's lifetime: the guard stops when it is released.
@MainActor
public final class GuardedAccounts {
    public let manager: AccountManager
    public let sessionGuard: SessionGuard

    public init(storage: any SecureStorage) {
        let manager = AccountManager(store: AccountStore(storage: storage), onEvent: SessionLog.record)
        self.manager = manager
        #if os(macOS)
        self.sessionGuard = SessionGuard(gate: manager.refreshGate, unsaved: manager.unsavedRenewals)
        #else
        self.sessionGuard = SessionGuard(gate: manager.refreshGate)
        #endif
    }
}
#endif
