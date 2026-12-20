namespace YoruMimizuku.Core.Tests;

public class DesktopDesignTests
{
    private static double Contrast(int foreground, int background)
    {
        var a = DesignTokens.Luminance(foreground);
        var b = DesignTokens.Luminance(background);
        return (Math.Max(a, b) + 0.05) / (Math.Min(a, b) + 0.05);
    }

    [Fact]
    public void DesktopReferenceLayout()
    {
        Assert.Equal(236, DesignMetrics.SidebarWidth);
        Assert.Equal(600, DesignMetrics.TimelineWidth);
        Assert.Equal(428, DesignMetrics.DetailWidth);
        Assert.Equal(78, DesignMetrics.AccountBarHeight);
        Assert.Equal(24, DesignMetrics.PostHorizontalPadding);
        Assert.Equal(42, DesignMetrics.AvatarSize);
        Assert.Equal(14, DesignMetrics.AvatarGap);
        Assert.Equal(12, DesignMetrics.MediaCornerRadius);
        Assert.Equal(204, DesignMetrics.SceneryHeight);
    }

    [Fact]
    public void SceneryRequiresAtLeast204FreePixels()
    {
        Assert.True(SidebarScenery.IsVisible(true, 600, 396));
        Assert.False(SidebarScenery.IsVisible(true, 600, 397));
    }

    [Fact]
    public void SceneryStaysHiddenWhenDisabled()
    {
        Assert.False(SidebarScenery.IsVisible(false, 900, 100));
    }

    [Fact]
    public void OverflowingListHidesScenery()
    {
        Assert.False(SidebarScenery.IsVisible(true, 300, 800));
    }

    [Fact]
    public void DefaultAppearanceFollowsSystem()
    {
        Assert.Equal(AppearanceMode.System, default(AppearanceMode));
    }

    [Fact]
    public void StoredAppearanceNamesAreStable()
    {
        Assert.Equal(["system", "light", "dark"], Enum.GetValues<AppearanceMode>().Select(mode => mode.StoredValue()));
    }

    [Fact]
    public void ReadsStoredAppearanceWithSystemFallback()
    {
        Assert.Equal(AppearanceMode.Dark, AppearanceSettings.FromStored("dark"));
        Assert.Equal(AppearanceMode.Light, AppearanceSettings.FromStored("light"));
        Assert.Equal(AppearanceMode.System, AppearanceSettings.FromStored("system"));
        Assert.Equal(AppearanceMode.System, AppearanceSettings.FromStored("sepia"));
        Assert.Equal(AppearanceMode.System, AppearanceSettings.FromStored(null));
    }

    [Fact]
    public void ContrastMatchesWcag()
    {
        Assert.Equal(21, Contrast(0, 0xFFFFFF), 2);
        Assert.Equal(4.48, Contrast(0x777777, 0xFFFFFF), 2);
    }

    [Fact]
    public void DesktopPalettesMatchTheDesign()
    {
        var light = DesignTokens.Light;
        var dark = DesignTokens.Dark;
        Assert.Equal((0xFFFFFF, 0xF5F7FC, 0xFFFFFF), (light.Content, light.Side, light.Field));
        Assert.Equal((0x121E36, 0x243149, 0x53647D), (light.Heading, light.Body, light.Secondary));
        Assert.Equal((0xDDE3EE, 0xECF3FF, 0xDEE8FF), (light.Separator, light.Selection, light.NavSelection));
        Assert.Equal((0x345DCE, 0xFFFFFF), (light.Accent, light.AccentForeground));
        Assert.Equal((0x274FB3, 0x08735D, 0xC02756), (light.Link, light.Repost, light.Like));
        Assert.Equal((0xFFF0EB, 0x9C3523), (light.ErrorTint, light.Error));

        Assert.Equal((0x111521, 0x181D2C, 0x22293E), (dark.Content, dark.Side, dark.Field));
        Assert.Equal((0xF2F4FF, 0xDCE1F0, 0x9DAAC2), (dark.Heading, dark.Body, dark.Secondary));
        Assert.Equal((0x30374A, 0x1A2339, 0x2B3856), (dark.Separator, dark.Selection, dark.NavSelection));
        Assert.Equal((0x98B5FF, 0x111521), (dark.Accent, dark.AccentForeground));
        Assert.Equal((0xA1B9FF, 0x6DDABF, 0xFF819E), (dark.Link, dark.Repost, dark.Like));
        Assert.Equal((0x392A31, 0xFFBAAB), (dark.ErrorTint, dark.Error));
    }

    [Fact]
    public void EveryTextTokenReadsAtAAOnAllFiveSurfaces()
    {
        foreach (var p in new[] { DesignTokens.Light, DesignTokens.Dark })
        {
            int[] texts = [p.Heading, p.Body, p.Secondary, p.Link, p.Like, p.Repost];
            int[] surfaces = [p.Content, p.Side, p.Field, p.Selection, p.NavSelection];
            foreach (int text in texts)
            foreach (int surface in surfaces)
                Assert.True(Contrast(text, surface) >= 4.5, $"#{text:X6} on #{surface:X6}");
        }
    }

    [Fact]
    public void ErrorTextReadsAtAAOnErrorTint()
    {
        foreach (var p in new[] { DesignTokens.Light, DesignTokens.Dark })
            Assert.True(Contrast(p.Error, p.ErrorTint) >= 4.5);
    }

    [Fact]
    public void AccentForegroundReadsAtAAOnAccent()
    {
        foreach (var p in new[] { DesignTokens.Light, DesignTokens.Dark })
            Assert.True(Contrast(p.AccentForeground, p.Accent) >= 4.5);
    }

    [Fact]
    public void RandomA11yOrientsBackgroundAndTextAndKeepsAccent()
    {
        var light = DesignTokens.Light.WithPair(0x1B2A41, 0xF4E9CD);
        var dark = DesignTokens.Dark.WithPair(0x1B2A41, 0xF4E9CD);
        Assert.Equal((0xF4E9CD, 0x1B2A41, 0x1B2A41), (light.Content, light.Heading, light.Body));
        Assert.Equal((0x1B2A41, 0xF4E9CD), (dark.Content, dark.Heading));
        Assert.Equal(0x345DCE, light.Accent);
    }
}
