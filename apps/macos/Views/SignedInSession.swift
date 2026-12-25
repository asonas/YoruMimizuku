import SwiftUI

/// Identifies a sign-in, including re-logins that keep the same account DID.
struct SignedInSession: Hashable {
    let did: String
    let generation: Int
}

extension View {
    /// Shares one key so rebuilding the signed-in view also restarts its load.
    func signedInSession(
        _ session: SignedInSession,
        load: @escaping @MainActor () async -> Void
    ) -> some View {
        self.id(session).task(id: session) { await load() }
    }
}
