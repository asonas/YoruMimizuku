namespace YoruMimizuku.Core;

/// <summary>Unseen rows from successive head pages, in newest-first order.</summary>
public sealed class PendingRows<T>(Func<T, string> key)
{
    private List<T> _rows = [];

    public int Count => _rows.Count;

    public void Receive(IEnumerable<T> page, IEnumerable<string> displayedKeys)
    {
        var seen = displayedKeys.ToHashSet();
        _rows = page.Concat(_rows).Where(row => seen.Add(key(row))).ToList();
    }

    public void RemoveWhere(Predicate<T> matches) => _rows.RemoveAll(matches);

    public IReadOnlyList<T> Take()
    {
        var result = _rows;
        _rows = [];
        return result;
    }
}

/// <summary>Order at capture time and the first visible row's top relative to the viewport.</summary>
public sealed record ReadingPosition(IReadOnlyList<string> Order, int First, double Top)
{
    public (int Index, double Top)? Resolve(IReadOnlyList<string> current)
    {
        var indices = new Dictionary<string, int>();
        for (int i = 0; i < current.Count; i++) indices.TryAdd(current[i], i);
        for (int distance = 0; distance < Order.Count; distance++)
        {
            // On a tie continue forward in reading order.
            if (First + distance < Order.Count && indices.TryGetValue(Order[First + distance], out var next))
                return (next, Top);
            if (First >= distance && indices.TryGetValue(Order[First - distance], out var previous))
                return (previous, Top);
        }
        return null;
    }
}
