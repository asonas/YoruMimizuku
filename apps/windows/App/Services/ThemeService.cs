using System;
using System.Globalization;
using System.Text.RegularExpressions;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Media;
using Windows.UI;
using Windows.UI.ViewManagement;
using YoruMimizuku.Core;

namespace YoruMimizuku.App.Services;

public sealed class ThemeService
{
    public static ThemeService Shared { get; } = new();
    public void Apply(Color background, Color text) =>
        AppSettings.Shared.ThemePair = $"{Hex(background)}|{Hex(text)}";

    public void Reset() => AppSettings.Shared.ThemePair = null;

    // ContentDialog opens in a separate popup and otherwise uses the OS theme.
    public static Windows.Foundation.IAsyncOperation<ContentDialogResult> ShowAsync(ContentDialog dialog)
    {
        dialog.SetBinding(FrameworkElement.RequestedThemeProperty, new Binding
        {
            Source = dialog.XamlRoot.Content,
            Path = new PropertyPath(nameof(FrameworkElement.RequestedTheme)),
            Mode = BindingMode.OneWay
        });
        return dialog.ShowAsync();
    }

    public void UpdateBrushes(bool dark, bool highContrast)
    {
        var p = dark ? DesignTokens.Dark : DesignTokens.Light;
        if (highContrast)
        {
            var system = new UISettings();
            int SystemRgb(UIElementType type)
            {
                var color = system.UIElementColor(type);
                return color.R << 16 | color.G << 8 | color.B;
            }

            int bg = SystemRgb(UIElementType.Window), fg = SystemRgb(UIElementType.WindowText);
            int accent = SystemRgb(UIElementType.Highlight), onAccent = SystemRgb(UIElementType.HighlightText);
            p = new DesignTokens(bg, bg, bg, fg, fg, fg, fg, bg, bg, accent, onAccent, fg, fg, fg, bg, fg);
        }
        else if (AppSettings.Shared.ThemePair?.Split('|') is { Length: 2 } pair &&
                 int.TryParse(pair[0], NumberStyles.HexNumber, null, out int background) &&
                 int.TryParse(pair[1], NumberStyles.HexNumber, null, out int text))
        {
            p = p.WithPair(background, text);
        }

        Set("AppBackgroundBrush", p.Content);
        Set("AppSideBrush", p.Side);
        Set("AppFieldBrush", p.Field);
        Set("AppTextBrush", p.Heading);
        Set("AppBodyBrush", p.Body);
        Set("AppSecondaryTextBrush", p.Secondary);
        Set("AppTertiaryTextBrush", p.Secondary);
        Set("AppHairlineBrush", p.Separator);
        Set("AppSelectionBrush", p.Selection);
        Set("AppNavSelectionBrush", p.NavSelection);
        Set("AppAccentBrush", p.Accent);
        Set("AppAccentForegroundBrush", p.AccentForeground);
        Set("AppLinkBrush", p.Link);
        Set("AppLikeBrush", p.Like);
        Set("AppRepostBrush", p.Repost);
        Set("AppErrorBrush", p.Error);
        Set("AppErrorTintBrush", p.ErrorTint);
        Set("AppRowHoverBrush", dark ? 0xFFFFFF : p.Heading, dark ? (byte)13 : (byte)11);
    }

    private static void Set(string key, int rgb, byte alpha = 255)
    {
        var brush = (SolidColorBrush)Application.Current.Resources[key];
        brush.Color = Color.FromArgb(alpha, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
    }

    private static string Hex(Color c) => $"{c.R:X2}{c.G:X2}{c.B:X2}";

    /// <summary>
    /// Extract the first two hex colours from a randoma11y URL (background then
    /// text). Accepts <c>#RRGGBB</c> or bare <c>RRGGBB</c> tokens.
    /// </summary>
    public static bool TryParseRandomA11yUrl(string url, out Color background, out Color text)
    {
        background = default;
        text = default;
        if (string.IsNullOrWhiteSpace(url)) return false;

        var matches = Regex.Matches(url, "#?([0-9a-fA-F]{6})");
        if (matches.Count < 2) return false;
        background = HexToColor(matches[0].Groups[1].Value);
        text = HexToColor(matches[1].Groups[1].Value);
        return true;
    }

    private static Color HexToColor(string hex)
    {
        var r = Convert.ToByte(hex.Substring(0, 2), 16);
        var g = Convert.ToByte(hex.Substring(2, 2), 16);
        var b = Convert.ToByte(hex.Substring(4, 2), 16);
        return Color.FromArgb(255, r, g, b);
    }
}
