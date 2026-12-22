using YoruMimizuku.App.Services;

namespace YoruMimizuku.App.Interop.Tests;

public class RelativeTimeTests
{
    [Theory]
    [InlineData(0, "今")]
    [InlineData(30, "30秒")]
    [InlineData(120, "2分")]
    [InlineData(3 * 3600, "3時間")]
    [InlineData(2 * 86400, "2日")]
    public void DesktopTimestampsUseJapaneseUnits(int secondsAgo, string expected)
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_000_000);
        var createdAt = now.AddSeconds(-secondsAgo).ToString("O");

        Assert.Equal(expected, RelativeTime.Format(createdAt, now));
    }
}
