#if canImport(SwiftUI)
import SwiftUI

/// Identifies a sign-in, including re-logins that keep the same account DID.
public struct SignedInSession: Hashable, Sendable {
    public let did: String
    public let generation: Int

    public init(did: String, generation: Int) {
        self.did = did
        self.generation = generation
    }
}

extension View {
    /// Shares one rebuild/load key and prevents cancelled sign-ins from applying stale results.
    @MainActor
    public func signedInSession<Value>(
        _ session: SignedInSession,
        load: @escaping @MainActor () async -> Value,
        apply: @escaping @MainActor (Value) -> Void
    ) -> some View {
        self.id(session).task(id: session) { @MainActor in
            let value = await load()
            guard !Task.isCancelled else { return }
            apply(value)
        }
    }
}
#endif
