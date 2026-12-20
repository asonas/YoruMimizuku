/// The window appearance chosen in settings: follow the system, or keep light or
/// dark. The raw values are persisted.
public enum AppearanceMode: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    public static let `default`: AppearanceMode = .system

    /// The stored choice, or the default when nothing or an unknown value is stored.
    public init(stored: String?) {
        self = stored.flatMap(AppearanceMode.init(rawValue:)) ?? .default
    }
}
