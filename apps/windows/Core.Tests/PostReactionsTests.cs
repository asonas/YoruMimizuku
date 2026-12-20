namespace YoruMimizuku.Core.Tests;

public class PostReactionsTests
{
    [Fact]
    public async Task PendingLikeIsSharedByViewerAndUriAndRolledBackOnFailure()
    {
        var reactions = new PostReactions();
        var feed = reactions.For("viewer", "post", 3, null, 1, null);
        var server = new TaskCompletionSource<string>();
        var request = feed.Like.SetAsync(true, () => server.Task, _ => Task.CompletedTask);
        var thread = reactions.For("viewer", "post", 3, null, 1, null);
        Assert.True(thread.Like.IsOn);
        Assert.Equal(4, thread.Like.Count);
        Assert.False(reactions.For("other", "post", 3, null, 1, null).Like.IsOn);
        await thread.Like.SetAsync(false, () => Task.FromResult("duplicate"), _ => Task.CompletedTask);
        Assert.True(feed.Like.IsOn);

        server.SetException(new IOException());
        await request;
        Assert.False(thread.Like.IsOn);
        Assert.Equal(3, feed.Like.Count);
    }

    [Fact]
    public async Task UndoUsesTheRepostRecordAndRestoresTheLatestCountWithoutLosingTheLike()
    {
        var reactions = new PostReactions();
        var feed = reactions.For("viewer", "post", 3, null, 1, "repost");
        var server = new TaskCompletionSource();
        string? deleted = null;
        var request = feed.Repost.SetAsync(false, () => Task.FromResult("unexpected"),
            uri => { deleted = uri; return server.Task; });
        Assert.Equal("repost", deleted);
        Assert.False(feed.Repost.IsOn);
        await feed.Like.SetAsync(true, () => Task.FromResult("like"), _ => Task.CompletedTask);
        var thread = reactions.For("viewer", "post", 3, null, 5, "repost", readAt: 0);
        Assert.Equal(4, thread.Repost.Count);
        server.SetException(new IOException());
        await request;
        Assert.True(thread.Like.IsOn);
        Assert.True(feed.Repost.IsOn);
        Assert.Equal(5, feed.Repost.Count);
    }
}
