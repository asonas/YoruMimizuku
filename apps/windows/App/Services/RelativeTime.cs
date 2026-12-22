using System;
using System.Globalization;

namespace YoruMimizuku.App.Services;

/// <summary>
/// Japanese relative timestamps for posts and conversations, matching the
/// macOS desktop's RelativeTimeFormatter(style: .japanese).
/// </summary>
public static class RelativeTime
{
    public static string Format(string isoCreatedAt) => Format(isoCreatedAt, DateTimeOffset.Now);

    public static string Format(string isoCreatedAt, DateTimeOffset now)
    {
        if (!DateTimeOffset.TryParse(isoCreatedAt, CultureInfo.InvariantCulture,
                DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var created))
        {
            return "";
        }
        var seconds = (int)(now - created).TotalSeconds;
        if (seconds < 5) return "今";
        if (seconds < 60) return $"{seconds}秒";
        var minutes = seconds / 60;
        if (minutes < 60) return $"{minutes}分";
        var hours = minutes / 60;
        if (hours < 24) return $"{hours}時間";
        var days = hours / 24;
        return $"{days}日";
    }
}
