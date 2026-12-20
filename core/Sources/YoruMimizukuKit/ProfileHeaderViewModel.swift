import Foundation

/// A user's profile as the author tab header renders it. Everything but the DID
/// and handle is optional: the actor may not have set it, the counts may be
/// missing from the response, and the snapshot taken from a tapped avatar has
/// neither bio nor counts.
public struct AuthorProfile: Equatable, Sendable {
    public let did: String
    public let handle: String
    public let displayName: String?
    public let avatarURL: URL?
    public let bio: String?
    public let followersCount: Int?
    public let followsCount: Int?
    public let postsCount: Int?

    public init(
        did: String, handle: String, displayName: String?, avatarURL: URL?, bio: String?,
        followersCount: Int? = nil, followsCount: Int? = nil, postsCount: Int? = nil
    ) {
        self.did = did
        self.handle = handle
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.bio = bio
        self.followersCount = followersCount
        self.followsCount = followsCount
        self.postsCount = postsCount
    }

    /// The handle to copy, without the @; nil when it did not resolve.
    public var copyableHandle: String? {
        handle == "handle.invalid" ? nil : handle
    }

    /// A count as the header shows it: grouped (`1,284`), or `—` when unknown,
    /// so an unknown count never reads as zero.
    public static func countText(_ count: Int?) -> String {
        guard let count else { return "—" }
        return count.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}

/// Resolves an actor's profile for the author tab header. The app provides the live
/// implementation (authenticated XRPC + mapping); tests inject a stub.
public protocol AuthorProfileLoading: Sendable {
    func loadProfile(actor: String) async throws -> AuthorProfile
}

/// Drives the author tab's profile header. Holds the loaded profile (or an initial
/// snapshot captured from the tapped avatar so the header renders before the fetch
/// completes). The header is cosmetic, so a failed load keeps any initial snapshot
/// and flips `failed` rather than surfacing an error screen.
@MainActor
public final class ProfileHeaderViewModel: ObservableObject {
    @Published public private(set) var profile: AuthorProfile?
    @Published public private(set) var failed = false

    private let loader: AuthorProfileLoading
    private let actor: String

    public init(loader: AuthorProfileLoading, actor: String, initial: AuthorProfile? = nil) {
        self.loader = loader
        self.actor = actor
        self.profile = initial
    }

    /// Fetch the full profile. On success replaces `profile`; on failure keeps the
    /// initial snapshot (if any) and sets `failed`.
    public func load() async {
        do {
            profile = try await loader.loadProfile(actor: actor)
            failed = false
        } catch {
            failed = true
        }
    }
}
