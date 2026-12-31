/// The colors of the macOS window, taken from the desktop design (the Elyx
/// project's `night` light tokens and `dark` tokens) in a light and a dark set. A randoma11y pair, when set, replaces only the background
/// and text (and the neutrals derived from them); accent and reaction colors stay.
public struct DesignTokens: Equatable, Sendable {
    /// Post lists and panes.
    public var content: PaletteColor
    /// Toolbars and headers.
    public var chrome: PaletteColor
    /// The sidebar (translucent in the prototype).
    public var side: PaletteColor
    /// Headings and names.
    public var fg: PaletteColor
    /// Post body text.
    public var body: PaletteColor
    /// Secondary labels.
    public var fg2: PaletteColor
    /// Handles, times and counts.
    public var fg3: PaletteColor
    /// The outline of a button drawn without a fill.
    public var controlBorder: PaletteColor
    public var separator: PaletteColor
    public var hover: PaletteColor
    /// The selected post: a dim fill under normal text.
    public var selection: PaletteColor
    /// The selected sidebar item.
    public var navSelection: PaletteColor
    public var accent: PaletteColor
    /// Text and icons drawn on an accent fill.
    public var accentForeground: PaletteColor
    public var accentTint: PaletteColor
    /// Links in post text, and the selected sidebar item's label and icon.
    public var link: PaletteColor
    public var like: PaletteColor
    public var repost: PaletteColor
    public var warn: PaletteColor
    public var warnTint: PaletteColor
    /// Error messages, drawn on `errorTint`.
    public var error: PaletteColor
    public var errorTint: PaletteColor
    /// Records from other AT Protocol apps.
    public var proto: PaletteColor
    public var protoTint: PaletteColor
    /// Text fields.
    public var field: PaletteColor

    /// The tokens for an appearance, with a randoma11y pair laid over the
    /// background and text when `override` is set.
    public static func resolve(dark: Bool, override: ThemePalette?) -> DesignTokens {
        var tokens = dark ? Self.dark : Self.light
        guard let override else { return tokens }
        let pair = override.oriented(dark: dark)
        let (bg, text) = (pair.background, pair.text)
        tokens.content = bg
        tokens.field = bg
        tokens.chrome = bg.blended(toward: text, fraction: 0.05)
        tokens.side = bg.blended(toward: text, fraction: 0.08)
        tokens.fg = text
        tokens.body = text
        tokens.fg2 = text.blended(toward: bg, fraction: 0.28)
        tokens.fg3 = text.blended(toward: bg, fraction: 0.38)
        tokens.controlBorder = text.withOpacity(0.25)
        tokens.separator = text.withOpacity(0.1)
        tokens.hover = text.withOpacity(0.045)
        tokens.selection = text.withOpacity(0.08)
        tokens.navSelection = text.withOpacity(0.12)
        return tokens
    }

    private static func hex(_ value: UInt32, _ opacity: Double = 1) -> PaletteColor {
        PaletteColor(
            colorSpace: .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: opacity
        )
    }

    // Every text token reads at WCAG AA (4.5:1) on content, side, field and both
    // selections (`DesignTokensTests`). Accent tints and hover are not in the
    // design; they are the accent and the text at a low opacity.
    public static let light = DesignTokens(
        content: hex(0xFFFFFF), chrome: hex(0xF5F7FC), side: hex(0xF5F7FC),
        fg: hex(0x121E36), body: hex(0x243149), fg2: hex(0x53647D), fg3: hex(0x53647D),
        controlBorder: hex(0xC3CFE3), separator: hex(0xDDE3EE), hover: hex(0x121E36, 0.045),
        selection: hex(0xECF3FF), navSelection: hex(0xDEE8FF),
        accent: hex(0x345DCE), accentForeground: hex(0xFFFFFF), accentTint: hex(0x345DCE, 0.1),
        link: hex(0x274FB3), like: hex(0xC02756), repost: hex(0x08735D),
        warn: hex(0x8A5300), warnTint: hex(0xFBF0DE), error: hex(0x9C3523), errorTint: hex(0xFFF0EB),
        proto: hex(0x0E6E66), protoTint: hex(0xE2F3F0), field: hex(0xFFFFFF)
    )

    public static let dark = DesignTokens(
        content: hex(0x111521), chrome: hex(0x181D2C), side: hex(0x181D2C),
        fg: hex(0xF2F4FF), body: hex(0xDCE1F0), fg2: hex(0x9DAAC2), fg3: hex(0x9DAAC2),
        controlBorder: hex(0x495B84), separator: hex(0x30374A), hover: hex(0xFFFFFF, 0.05),
        selection: hex(0x1A2339), navSelection: hex(0x2B3856),
        accent: hex(0x98B5FF), accentForeground: hex(0x111521), accentTint: hex(0x98B5FF, 0.18),
        link: hex(0xA1B9FF), like: hex(0xFF819E), repost: hex(0x6DDABF),
        warn: hex(0xF2B65E), warnTint: hex(0x3A2B14), error: hex(0xFFBAAB), errorTint: hex(0x392A31),
        proto: hex(0x5FD3C4), protoTint: hex(0x133230), field: hex(0x22293E)
    )
}
