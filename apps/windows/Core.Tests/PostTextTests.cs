namespace YoruMimizuku.Core.Tests;

public class PostTextTests
{
    [Fact]
    public void RemovesTrailingNewlines()
    {
        Assert.Equal("hello", PostText.TrimTrailingWhitespace("hello\n\n"));
    }

    [Fact]
    public void PreservesInteriorBreaksWhileDroppingTrailingBlankLines()
    {
        Assert.Equal("line1\n\nline2", PostText.TrimTrailingWhitespace("line1\n\nline2\n \n"));
    }

    [Fact]
    public void RemovesTrailingSpacesAndTabs()
    {
        Assert.Equal("hi", PostText.TrimTrailingWhitespace("hi \t "));
    }

    [Fact]
    public void AllWhitespaceBecomesEmpty()
    {
        Assert.Equal("", PostText.TrimTrailingWhitespace("  \n\t\n"));
    }

    [Fact]
    public void TextWithoutTrailingWhitespaceIsUnchanged()
    {
        Assert.Equal("no trailing", PostText.TrimTrailingWhitespace("no trailing"));
    }

    [Fact]
    public void JapaneseAndJoinedEmojiUseTheGraphemeBudget()
    {
        const string joined = "\U0001F469\u200D\U0001F4BB";
        var full = new PostDraft(new string('あ', 298) + "か\u3099" + joined);
        Assert.Equal(0, full.Remaining);
        Assert.Null(full.ValidationError);
        Assert.NotNull((full with { Text = full.Text + "あ" }).ValidationError);
    }

    [Fact]
    public void AShortEnoughPostStillHasAUtf8ByteLimit()
    {
        var atLimit = new PostDraft(string.Concat(Enumerable.Repeat("\U0001F469\u200D\U0001F4BB", 272)) + "12345678");
        Assert.Null(atLimit.ValidationError);
        Assert.NotNull((atLimit with { Text = atLimit.Text + "9" }).ValidationError);
    }
}
