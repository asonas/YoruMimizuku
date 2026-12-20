import Foundation

/// Named layout metrics shared by every platform UI. These are the vocabulary
/// used in design discussions ("PostRow の actionBarTopGap を 6→8 に"): the
/// identifier in conversation IS the identifier in code. Values are documented
/// where they apply; changing one here changes every platform.
public enum DesignMetrics {
    /// Gap between the post body/media block and the action bar (PostRow).
    public static let actionBarTopGap: Double = 6
    /// Horizontal spacing between reply / repost / like / link actions.
    public static let actionBarItemSpacing: Double = 26
    /// Gap above inline media, link cards, and quote cards (PostRow).
    public static let mediaTopGap: Double = 3
    /// Gutter between tiles in the 2+ image grid (PostRow imageGrid).
    public static let gridGutter: Double = 5
    /// Fixed tile height in the 2+ image grid.
    public static let gridTileHeight: Double = 140
    /// Corner radius of thumbnails, posters, and media curtains.
    public static let thumbnailCornerRadius: Double = 10
    /// Minimum tappable area on touch platforms (Apple HIG: 44×44pt). macOS
    /// pointer targets are exempt; iPadOS controls reach this by giving the
    /// Button a 44pt minimum frame while keeping the glyph at its visual size.
    public static let minimumTouchTarget: Double = 44

    // The desktop design's reference layout (a 1264 × 944 window). macOS only;
    // the iPad app does not read these. Pane widths are ideals for the native
    // split view, not fixed frames.

    /// The sidebar's ideal width.
    public static let desktopSidebarWidth: Double = 236
    /// The timeline's ideal width.
    public static let desktopTimelineWidth: Double = 600
    /// The detail pane's ideal width.
    public static let desktopDetailWidth: Double = 428
    /// The account bar at the foot of the sidebar.
    public static let desktopAccountBarHeight: Double = 78
    /// Left and right padding of a timeline post.
    public static let desktopPostHorizontalPadding: Double = 24
    /// A timeline post's avatar, at comfortable density.
    public static let desktopAvatarSize: Double = 42
    /// Gap between a post's avatar and its text.
    public static let desktopAvatarGap: Double = 14
    /// Corner radius of a timeline post's images and media.
    public static let desktopMediaCornerRadius: Double = 12
    /// The sidebar scenery's height, and the spare room it needs to be shown.
    public static let desktopSceneryHeight: Double = 204

    /// Vertical spacing of the author/body/media/actions stack, by density.
    public static func bodyStackSpacing(_ density: DisplayDensity) -> Double {
        density == .compact ? 2 : 4
    }

    /// Extra space between lines of post body text, as a fraction of the body
    /// font size, by density. A ratio rather than points so the spacing grows
    /// with the user's chosen text size; Japanese text needs about half an em.
    public static func bodyLineSpacingRatio(_ density: DisplayDensity) -> Double {
        density == .compact ? 0.25 : 0.5
    }

    /// Maximum media width in the vertical (non-reflow) layout, by density.
    public static func mediaMaxWidth(_ density: DisplayDensity) -> Double {
        density == .compact ? 320 : 440
    }
}
