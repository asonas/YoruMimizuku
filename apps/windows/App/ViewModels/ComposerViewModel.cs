using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;
using YoruMimizuku.Core;

namespace YoruMimizuku.App.ViewModels;

/// <summary>One editor belongs to one account and one draft, including its original targets.</summary>
public sealed class ComposerViewModel : ObservableObject
{
    private IAccountClient _account;
    private readonly DraftStore _store;
    private SavedDraft _draft;
    private readonly SemaphoreSlim _writing = new(1, 1);
    private bool _dirty;

    public ComposerViewModel(IAccountClient account, DraftStore store, SavedDraft draft)
    {
        if (draft.Did != account.Did || (draft.Pending is { } pending && pending.Did != account.Did))
            throw new ArgumentException("下書きと投稿元のアカウントが異なります。", nameof(draft));
        _account = account;
        _store = store;
        _draft = draft;
        _dirty = draft.Revision == 0 && HasContent;
    }

    public Guid Id => _draft.Id;
    public string Did => _draft.Did;
    public string? TargetLabel => _draft.TargetLabel;
    public PostDraft Post => _draft.Post;
    public bool HasPending => _draft.Pending is not null;
    public bool IsBusy { get; private set; }
    public bool IsClosed { get; private set; }
    public string? ErrorMessage { get; private set; }
    public bool CanEdit => !IsBusy && !HasPending && !IsClosed;
    public bool NeedsLogin { get; private set; }
    private bool _isComposing;
    public bool IsComposing
    {
        get => _isComposing;
        set => SetProperty(ref _isComposing, value);
    }

    public bool CanSubmitOnEnter(bool control, bool repeat) => control && !repeat && CanSubmit;
    public bool CanSubmit => !IsComposing && !NeedsLogin && CanEdit && Post.ValidationError is null &&
        (!string.IsNullOrWhiteSpace(Text) || Images.Count > 0 || Post.Video is not null || Post.Quote is not null);
    public bool IsSaved => _draft.Revision > 0 && !_dirty && SaveError is null && !IsClosed;
    public bool HasContent => Text.Length > 0 || Images.Count > 0 || Post.Video is not null || Post.Quote is not null;
    public IReadOnlyList<DraftImage> Images => Post.Images ?? [];
    public bool CanAddImage => CanEdit && Post.Video is null && Images.Count < PostDraft.MaxImages;
    public bool CanAddVideo => CanEdit && Post.Video is null && Images.Count == 0;
    public string? SaveError { get; private set; }

    public string Text
    {
        get => Post.Text;
        set => Edit(Post with { Text = value });
    }

    private void Edit(PostDraft post)
    {
        if (!CanEdit || post == Post) return;
        _draft = _draft with { Post = post };
        _dirty = _draft.Revision > 0 || HasContent;
        if (!_dirty) SaveError = null;
        OnPropertyChanged(string.Empty);
    }

    public bool AddImage(DraftImage image)
    {
        if (!CanAddImage) return false;
        Edit(Post with { Images = [.. Images, image] });
        return true;
    }

    public void SetImageAlt(int index, string alt)
    {
        var images = Images.ToArray();
        images[index] = images[index] with { Alt = alt };
        Edit(Post with { Images = images });
    }

    public void RemoveImage(int index) =>
        Edit(Post with { Images = Images.Where((_, i) => i != index).ToArray() });

    public bool SetVideo(DraftVideo video)
    {
        if (!CanAddVideo) return false;
        Edit(Post with { Video = video });
        return true;
    }

    public void SetVideoAlt(string alt)
    {
        if (Post.Video is { } video) Edit(Post with { Video = video with { Alt = alt } });
    }

    public void RemoveVideo() => Edit(Post with { Video = null });

    public async Task<bool> DiscardAsync()
    {
        if (IsBusy || IsClosed) return false;
        IsBusy = true;
        OnPropertyChanged(string.Empty);
        await _writing.WaitAsync();
        try
        {
            if (_draft.Revision > 0) await _store.DeleteAsync(_draft);
            IsClosed = true;
            _dirty = false;
            return true;
        }
        catch
        {
            ErrorMessage = "下書きを破棄できませんでした。";
            return false;
        }
        finally
        {
            _writing.Release();
            IsBusy = false;
            OnPropertyChanged(string.Empty);
        }
    }

    public async Task<bool> SaveForCloseAsync()
    {
        if (IsBusy) return false;
        if (IsClosed) return true;
        IsBusy = true;
        OnPropertyChanged(string.Empty);
        try { return await SaveAsync(); }
        finally
        {
            IsBusy = false;
            OnPropertyChanged(string.Empty);
        }
    }

    public async Task<bool> SaveAsync()
    {
        await _writing.WaitAsync();
        try
        {
            // An edit can arrive while a large attachment is being encrypted.
            while (_dirty)
            {
                var snapshot = _draft;
                var saved = await _store.SaveAsync(snapshot);
                _dirty = !ReferenceEquals(_draft, snapshot);
                _draft = _draft with { Revision = saved.Revision };
            }
            SaveError = null;
            return true;
        }
        catch (Exception ex)
        {
            SaveError = ex is InvalidOperationException ? ex.Message : "下書きを保存できませんでした。";
            return false;
        }
        finally
        {
            _writing.Release();
            OnPropertyChanged(string.Empty);
        }
    }

    public bool Resume(IAccountClient account)
    {
        if (account.Did != Did) return false;
        _account = account;
        NeedsLogin = false;
        ErrorMessage = null;
        OnPropertyChanged(string.Empty);
        return true;
    }

    public Task<bool> SubmitAsync() => CanSubmit ? RunAsync() : Task.FromResult(false);

    public Task<bool> CheckAsync() =>
        HasPending && !IsBusy && !IsClosed && !NeedsLogin ? RunAsync() : Task.FromResult(false);

    public bool CanResend { get; private set; }

    public Task<bool> ResendAsync() =>
        CanResend && !IsBusy && !IsClosed && !NeedsLogin ? RunAsync(resend: true) : Task.FromResult(false);

    private async Task<bool> RunAsync(bool resend = false)
    {
        IsBusy = true;
        var firstAttempt = !HasPending;
        CanResend = false;
        ErrorMessage = null;
        OnPropertyChanged(string.Empty);
        try
        {
            var prepared = _draft.Pending;
            if (prepared is not null)
            {
                // Check again on the explicit retry in case the first write just arrived.
                if (await _account.FindPublishedPostAsync(prepared) is not null)
                    return await CompleteAsync();
                if (!resend)
                {
                    CanResend = true;
                    return false;
                }
            }
            else
            {
                if (!await SaveAsync()) return false;
                prepared = await _account.PreparePostAsync(Post);
            }
            if (!await SavePendingAsync(prepared)) return false;
            await _account.PublishPostAsync(prepared);
            return await CompleteAsync();
        }
        catch (CoreException ex)
        {
            NeedsLogin = ex.SessionExpired;
            if (firstAttempt && HasPending && (ex.RequestRejected || NeedsLogin))
                await SavePendingAsync(null);
            ErrorMessage = NeedsLogin ? "同じアカウントで再ログインしてください。"
                : HasPending ? "投稿結果を確認できません。接続を確認してもう一度照合してください。"
                : ex.Kind == "offline" ? "オフラインのため投稿できません。接続が戻ったらもう一度送信してください。"
                : ex.FriendlyMessage ?? "投稿できませんでした。";
            return false;
        }
        finally
        {
            IsBusy = false;
            OnPropertyChanged(string.Empty);
        }
    }

    // Never issue the write until its exact record and key are durable.
    private async Task<bool> SavePendingAsync(PreparedPost? pending)
    {
        var previous = _draft;
        _draft = previous with { Pending = pending };
        _dirty = true;
        if (await SaveAsync()) return true;
        _draft = previous;
        // A later close or retry must persist the original editable (or pending) draft.
        _dirty = true;
        return false;
    }

    private async Task<bool> CompleteAsync()
    {
        IsClosed = true;
        try { await _store.DeleteAsync(_draft); }
        catch { ErrorMessage = "投稿済みですが、下書きを削除できませんでした。"; }
        return true;
    }
}
