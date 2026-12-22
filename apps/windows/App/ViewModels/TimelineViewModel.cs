using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;
using YoruMimizuku.App.Services;

namespace YoruMimizuku.App.ViewModels;

/// <summary>
/// Drives a feed (home timeline or a saved-filter search). Mirrors the Swift
/// TimelineViewModel state machine: initial load, infinite-scroll loadMore via
/// the cursor, and a deduplicated head held for explicit display.
/// </summary>
public sealed class TimelineViewModel : ObservableObject
{
    private readonly Func<string?, Task<TimelinePageDto>> _loadPage;
    private readonly Core.MutedAuthors _muted;
    private readonly Core.FeedThreading.Order _order;

    /// <summary>The account this feed reads as and acts as (like, repost, delete, compose).</summary>
    public IAccountClient Account { get; }

    public ObservableCollection<PostItem> Posts { get; } = new();

    private bool _isLoading;
    public bool IsLoading { get => _isLoading; private set => SetProperty(ref _isLoading, value); }

    private bool _isLoadingMore;
    public bool IsLoadingMore { get => _isLoadingMore; private set => SetProperty(ref _isLoadingMore, value); }

    // Failed-state, classified through the shared LoadFailure (carried on the
    // CoreException) so the feed can show a tailored title + message + retry,
    // matching macOS FeedView.failedState.
    private string? _failureTitle;
    public string? FailureTitle { get => _failureTitle; private set => SetProperty(ref _failureTitle, value); }

    private string? _failureMessage;
    public string? FailureMessage { get => _failureMessage; private set => SetProperty(ref _failureMessage, value); }

    private bool _hasError;
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }

    public ReadingState Reading { get; } = new();
    private readonly Core.PendingRows<PostItem> _pending = new(post => post.RowKey);
    private Task? _poll;
    private bool _loaded;
    private string? _cursor;
    public bool CanLoadMore => _cursor is not null;

    /// <param name="muted">The window's muted authors, whose posts every page leaves out.</param>
    public TimelineViewModel(IAccountClient account, Core.MutedAuthors muted, Func<string?, Task<TimelinePageDto>> loadPage,
        Core.FeedThreading.Order order = Core.FeedThreading.Order.Threaded)
    {
        Account = account;
        _muted = muted;
        _loadPage = loadPage;
        _order = order;
    }

    /// <summary>Home timeline feed.</summary>
    public static TimelineViewModel Home(IAccountClient account, Core.MutedAuthors muted) =>
        new(account, muted, cursor => account.TimelineLoadAsync(cursor), Core.FeedThreading.Order.Fetched);

    public async Task LoadAsync()
    {
        if (IsLoading) return;
        if (_loaded)
        {
            RemoveMutedPosts();
            await PollAsync();
            return;
        }
        IsLoading = true;
        HasError = false;
        try
        {
            var readAt = PostItem.Interactions.Version;
            var page = await _loadPage(null);
            Posts.Clear();
            foreach (var dto in Visible(page)) Posts.Add(new PostItem(dto, Account, readAt));
            _loaded = true;
            _cursor = page.Cursor;
            OnPropertyChanged(nameof(CanLoadMore));
            ApplyThreading();
            // A page made only of muted posts leaves no row to scroll to, so the next
            // page would never be requested; fetch it now, as macOS does.
            if (Posts.Count == 0 && page.Posts.Count > 0) await LoadMoreAsync();
        }
        catch (Exception ex)
        {
            var (title, message) = DescribeFailure(ex);
            FailureTitle = title;
            FailureMessage = message;
            HasError = true;
        }
        finally { IsLoading = false; }
    }

    /// <summary>Retry the initial load (used by the failed-state 再試行 button).</summary>
    public Task RetryAsync() => LoadAsync();

    /// <summary>Map a thrown error to a friendly title/message, preferring the shared
    /// LoadFailure classification carried on a <see cref="CoreException"/>.</summary>
    private static (string Title, string Message) DescribeFailure(Exception ex)
    {
        if (ex is CoreException { Title: { } t } ce)
        {
            return (t, ce.FriendlyMessage ?? ce.Message);
        }
        return ("読み込みに失敗しました", ex.Message);
    }

    public async Task LoadMoreAsync()
    {
        if (IsLoadingMore || _cursor is null) return;
        IsLoadingMore = true;
        try
        {
            var readAt = PostItem.Interactions.Version;
            var page = await _loadPage(_cursor);
            var existing = Posts.Select(p => p.RowKey).ToHashSet();
            foreach (var dto in Visible(page))
            {
                if (existing.Add(dto.RowKey)) Posts.Add(new PostItem(dto, Account, readAt));
            }
            _pending.RemoveWhere(p => existing.Contains(p.RowKey));
            Reading.PendingCount = _pending.Count;
            _cursor = page.Cursor == _cursor ? null : page.Cursor;
            OnPropertyChanged(nameof(CanLoadMore));
            ApplyThreading();
        }
        catch { /* keep current rows; a later scroll retries */ }
        finally { IsLoadingMore = false; }
    }

    public Task PollAsync()
    {
        if (!_loaded || IsLoading) return Task.CompletedTask;
        if (_poll is not { IsCompleted: false }) _poll = ReceiveAsync();
        return _poll;
    }

    private async Task ReceiveAsync()
    {
        try
        {
            var readAt = PostItem.Interactions.Version;
            var page = await _loadPage(null);
            _pending.Receive(Visible(page).Select(dto => new PostItem(dto, Account, readAt)),
                Posts.Select(post => post.RowKey));
            Reading.PendingCount = _pending.Count;
        }
        catch { /* A later poll retries, leaving held and visible posts intact. */ }
    }

    public async Task AcceptAsync()
    {
        if (HasError) { await RetryAsync(); return; }
        if (_pending.Count == 0) await PollAsync();
        if (_pending.Count == 0) return;
        Reading.Remember();
        var index = 0;
        foreach (var post in _pending.Take()) Posts.Insert(index++, post);
        Reading.PendingCount = 0;
        ApplyThreading();
        Reading.ShowHead();
    }

    private IEnumerable<PostDisplayDto> Visible(TimelinePageDto page) =>
        page.Posts.Where(p => !_muted.Hides(p.Id)).DistinctBy(p => p.RowKey);

    /// <summary>Drop the shown posts by authors muted since they loaded.</summary>
    public void RemoveMutedPosts()
    {
        var before = Posts.Count;
        _pending.RemoveWhere(p => _muted.Hides(p.Id));
        Reading.PendingCount = _pending.Count;
        for (var i = Posts.Count - 1; i >= 0; i--)
        {
            if (_muted.Hides(Posts[i].Id)) Posts.RemoveAt(i);
        }
        if (before != Posts.Count) ApplyThreading();
    }

    /// Use a distinct key per repost. Resolve a parent URI to the original row
    /// when present, falling back to its first repost before grouping in the core
    /// (FeedThreading), then reorder the collection in place with Move (preserving
    /// item containers and scroll) and stamp each row's connector flags.
    private void ApplyThreading()
    {
        if (Posts.Count == 0) return;
        if (_order == Core.FeedThreading.Order.Fetched)
        {
            // Following already has its display order, including accepted arrivals.
            foreach (var post in Posts) post.SetThreadConnectors(false, false);
            return;
        }

        var items = new List<ArrangeItemDto>(Posts.Count);
        var parentKeys = Posts.GroupBy(p => p.Id).ToDictionary(g => g.Key, g => g.FirstOrDefault(p => p.RowKey == p.Id)?.RowKey ?? g.First().RowKey);
        foreach (var p in Posts)
        {
            var parent = p.ReplyParent is { } reply ? parentKeys.GetValueOrDefault(reply.Id) : null;
            items.Add(new ArrangeItemDto(p.RowKey, p.AuthorDid ?? "", p.CreatedAt, parent));
        }

        var arranged = CoreOperations.FeedArrange(items);
        if (arranged.Count != Posts.Count) return;

        var byId = new Dictionary<string, PostItem>(Posts.Count);
        foreach (var p in Posts) byId[p.RowKey] = p;

        for (var target = 0; target < arranged.Count; target++)
        {
            var a = arranged[target];
            if (!byId.TryGetValue(a.Id, out var item)) return;
            item.SetThreadConnectors(a.ConnectsToPrevious, a.ConnectsToNext);
            if (Posts[target].RowKey == a.Id) continue;
            var cur = IndexOf(a.Id);
            if (cur > target) Posts.Move(cur, target);
        }
    }

    private int IndexOf(string id)
    {
        for (var i = 0; i < Posts.Count; i++) if (Posts[i].RowKey == id) return i;
        return -1;
    }

    public async Task DeletePostAsync(string id)
    {
        if (AtUri.Repo(id) != Account.Did) return;
        var removed = Posts.Select((post, index) => (post, index)).Where(x => x.post.Id == id).ToList();
        foreach (var (post, _) in removed) Posts.Remove(post);
        try
        {
            await Account.DeletePostAsync(id);
        }
        catch
        {
            foreach (var (post, index) in removed) Posts.Insert(Math.Min(index, Posts.Count), post);
            throw;
        }
        finally { ApplyThreading(); }
    }

    public void RemoveDeleted(string id)
    {
        _pending.RemoveWhere(post => post.Id == id);
        Reading.PendingCount = _pending.Count;
        var removed = Posts.Where(post => post.Id == id).ToList();
        foreach (var post in removed) Posts.Remove(post);
        if (removed.Count != 0) ApplyThreading();
    }
}
