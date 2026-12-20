/// When the sidebar draws its night scenery: only when the setting is on and the
/// list leaves at least the scenery's height empty under its last item. The
/// scenery's own height is not part of `contentHeight`, so showing it never
/// changes the answer, and a hidden scenery reserves no room.
public enum SidebarScenery {
    public static let minimumSpare = DesignMetrics.desktopSceneryHeight

    /// - Parameters:
    ///   - viewportHeight: the visible height of the scrolling list.
    ///   - contentHeight: the natural height of every item in it.
    public static func isVisible(enabled: Bool, viewportHeight: Double, contentHeight: Double) -> Bool {
        enabled && viewportHeight - contentHeight >= minimumSpare
    }
}
