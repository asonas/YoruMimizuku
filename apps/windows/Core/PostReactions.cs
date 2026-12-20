namespace YoruMimizuku.Core;

/// <summary>One optimistic state for all live presentations of a post, scoped to the viewer.</summary>
public sealed class PostReactions
{
    private readonly Dictionary<(string Viewer, string Uri), WeakReference<Actions>> _posts = [];
    private int _added;
    public long Version { get; private set; }

    public sealed record Actions(Reaction Like, Reaction Repost);

    public Actions For(string viewer, string uri, int likeCount, string? like, int repostCount, string? repost, long readAt = long.MaxValue)
    {
        var key = (viewer, uri);
        if (_posts.TryGetValue(key, out var weak) && weak.TryGetTarget(out var existing))
        {
            existing.Like.Receive(likeCount, like, readAt);
            existing.Repost.Receive(repostCount, repost, readAt);
            return existing;
        }
        if (++_added % 256 == 0)
        {
            foreach (var pair in _posts)
                if (!pair.Value.TryGetTarget(out _)) _posts.Remove(pair.Key);
        }
        var actions = new Actions(new Reaction(likeCount, like, () => ++Version), new Reaction(repostCount, repost, () => ++Version));
        _posts[key] = new(actions);
        return actions;
    }
}

public sealed class Reaction(int count, string? record, Func<long> commit)
{
    private long _lastCommit;
    private bool? _pending;
    public event Action? Changed;
    public bool IsOn => _pending ?? record is not null;
    public bool IsSending => _pending.HasValue;
    public int Count => Math.Max(0, count + (IsOn ? 1 : 0) - (record is null ? 0 : 1));

    // A fetch started before a successful write cannot undo it. A newer baseline
    // received during the write survives rollback, including unrelated reactions.
    internal void Receive(int freshCount, string? freshRecord, long readAt)
    {
        if (readAt < _lastCommit || (count == freshCount && record == freshRecord)) return;
        count = freshCount;
        record = freshRecord;
        Changed?.Invoke();
    }

    public async Task SetAsync(bool on, Func<Task<string>> create, Func<string, Task> delete)
    {
        if (IsSending || IsOn == on) return;
        var previous = record;
        _pending = on;
        Changed?.Invoke();
        try
        {
            string? result = null;
            if (on) result = await create();
            else await delete(previous!);
            count = Count;
            record = result;
            _lastCommit = commit();
        }
        catch { /* Dropping the overlay restores the latest confirmed state. */ }
        finally
        {
            _pending = null;
            Changed?.Invoke();
        }
    }
}
