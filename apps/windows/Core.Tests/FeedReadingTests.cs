namespace YoruMimizuku.Core.Tests;

public class FeedReadingTests
{
    [Fact]
    public void PollsAccumulateOnlyUnseenRowsUntilTheReaderAcceptsThem()
    {
        var incoming = new PendingRows<string>(row => row);
        string[] visible = ["a", "b"];
        incoming.Receive(["c", "c", "a"], visible);
        incoming.Receive(["d", "c", "b"], visible);

        Assert.Equal(2, incoming.Count);
        Assert.Equal(["a", "b"], visible);
        Assert.Equal(["d", "c"], incoming.Take());
        Assert.Equal(0, incoming.Count);
    }

    [Fact]
    public void ReadingAnchorFollowsTheSameRowAndFallsBackToTheNearestSurvivor()
    {
        var position = new ReadingPosition(["a", "b", "c", "d", "e"], 2, -31.5);
        Assert.Equal((3, -31.5), position.Resolve(["new", "a", "b", "c", "d", "e"]));
        Assert.Equal((1, -31.5), position.Resolve(["a", "d", "e"]));
        Assert.Equal((0, -31.5), position.Resolve(["b", "e"]));
        Assert.Null(position.Resolve(["other"]));
    }

    [Fact]
    public void RowsRemovedWhileHeldCannotReturnWithTheNextBatch()
    {
        var pending = new PendingRows<string>(row => row);
        pending.Receive(["muted", "kept"], []);
        pending.RemoveWhere(row => row == "muted");
        Assert.Equal(["kept"], pending.Take());
    }
}
