namespace YoruMimizuku.Core;

/// <summary>Desktop palette in sRGB (0xRRGGBB), matching DesignTokens.swift.</summary>
public sealed record DesignTokens(
    int Content, int Side, int Field, int Heading, int Body, int Secondary,
    int Separator, int Selection, int NavSelection, int Accent, int AccentForeground,
    int Link, int Repost, int Like, int ErrorTint, int Error)
{
    public static DesignTokens Light { get; } = new(
        Content: 0xFFFFFF, Side: 0xF5F7FC, Field: 0xFFFFFF,
        Heading: 0x121E36, Body: 0x243149, Secondary: 0x53647D,
        Separator: 0xDDE3EE, Selection: 0xECF3FF, NavSelection: 0xDEE8FF,
        Accent: 0x345DCE, AccentForeground: 0xFFFFFF,
        Link: 0x274FB3, Repost: 0x08735D, Like: 0xC02756,
        ErrorTint: 0xFFF0EB, Error: 0x9C3523);

    public static DesignTokens Dark { get; } = new(
        Content: 0x111521, Side: 0x181D2C, Field: 0x22293E,
        Heading: 0xF2F4FF, Body: 0xDCE1F0, Secondary: 0x9DAAC2,
        Separator: 0x30374A, Selection: 0x1A2339, NavSelection: 0x2B3856,
        Accent: 0x98B5FF, AccentForeground: 0x111521,
        Link: 0xA1B9FF, Repost: 0x6DDABF, Like: 0xFF819E,
        ErrorTint: 0x392A31, Error: 0xFFBAAB);

    public DesignTokens WithPair(int background, int text)
    {
        if ((Luminance(background) < Luminance(text)) != (Luminance(Content) < Luminance(Heading)))
            (background, text) = (text, background);

        int Blend(double weight)
        {
            int Channel(int shift) => (int)Math.Round(
                ((background >> shift) & 255) * (1 - weight) + ((text >> shift) & 255) * weight);
            return Channel(16) << 16 | Channel(8) << 8 | Channel(0);
        }

        return this with
        {
            Content = background, Field = background, Side = Blend(0.08),
            Heading = text, Body = text, Secondary = Blend(0.72),
            Separator = Blend(0.10), Selection = Blend(0.08), NavSelection = Blend(0.12),
        };
    }

    public static double Luminance(int rgb)
    {
        static double Linear(int channel)
        {
            double c = (channel & 255) / 255.0;
            return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * Linear(rgb >> 16) + 0.7152 * Linear(rgb >> 8) + 0.0722 * Linear(rgb);
    }
}
