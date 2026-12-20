using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;

namespace YoruMimizuku.App.ViewModels;

/// <summary>
/// Loads a single post's thread. Re-anchoring on another post opens that post as
/// a new page in the detail pane, so this model's anchor never changes.
/// </summary>
public sealed class ThreadViewModel : ObservableObject
{
    public string Anchor { get; }

    /// <summary>The account the thread is read and replied to as.</summary>
    public IAccountClient Account { get; }

    private PostItem? _focused;
    public PostItem? Focused { get => _focused; private set => SetProperty(ref _focused, value); }

    /// The descendant reply tree below the focused post (depth-tagged), mirroring
    /// the macOS conversation view's child tree.
    public IReadOnlyList<ThreadNodeDto> ReplyTree { get; private set; } = Array.Empty<ThreadNodeDto>();

    public long ReadAt { get; private set; }

    private bool _isLoading;
    public bool IsLoading { get => _isLoading; private set => SetProperty(ref _isLoading, value); }

    private string? _errorMessage;
    public string? ErrorMessage { get => _errorMessage; private set => SetProperty(ref _errorMessage, value); }

    public ThreadViewModel(IAccountClient account, string anchor) { Account = account; Anchor = anchor; }

    public async Task LoadAsync()
    {
        IsLoading = true;
        ErrorMessage = null;
        try
        {
            ReadAt = PostItem.Interactions.Version;
            var thread = await Account.ThreadLoadAsync(Anchor);
            Focused = new PostItem(thread.Focus, Account, ReadAt);
            ReplyTree = thread.Replies;
        }
        catch (Exception ex) { ErrorMessage = ex.Message; }
        finally { IsLoading = false; }
    }
}
