using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;

namespace YoruMimizuku.App.ViewModels;

/// <summary>The media tab owns its cursor, independently of the author's posts.</summary>
public sealed class AuthorMediaViewModel(IAccountClient account, string authorDid, Core.MutedAuthors muted)
{
    private readonly HashSet<string> _seen = [];
    private readonly HashSet<string> _cursors = [];
    private string? _cursor;

    public ObservableCollection<PostDisplayDto> Posts { get; } = [];
    public bool IsLoading { get; private set; }
    public bool CanLoadMore { get; private set; } = true;
    public string? Failure { get; private set; }

    public void Close() => CanLoadMore = false;

    public void RemoveDeleted(string id)
    {
        _seen.Add(id);
        for (var i = Posts.Count - 1; i >= 0; i--)
            if (Posts[i].Id == id) Posts.RemoveAt(i);
    }

    public async Task LoadMoreAsync()
    {
        if (IsLoading || !CanLoadMore) return;
        IsLoading = true;
        Failure = null;
        try
        {
            var count = Posts.Count;
            do
            {
                var page = await account.AuthorMediaLoadAsync(authorDid, _cursor);
                if (!CanLoadMore) return; // The profile was closed or muted during the request.
                foreach (var post in page.Posts)
                    if (!muted.Hides(post.Id) && _seen.Add(post.Id)) Posts.Add(post);
                _cursor = page.Cursor;
                CanLoadMore = !string.IsNullOrEmpty(_cursor) && _cursors.Add(_cursor);
                // A filtered or overlapping page may leave no new last tile to request the next page.
            } while (CanLoadMore && Posts.Count == count);
        }
        catch (Exception ex)
        {
            if (!CanLoadMore) return;
            Failure = (ex as CoreException)?.Title ?? "メディアを読み込めませんでした";
        }
        finally { IsLoading = false; }
    }
}
