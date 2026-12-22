using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Services;
using YoruMimizuku.App.ViewModels;
using YoruMimizuku.App.Views;
using YoruMimizuku.Core;

namespace YoruMimizuku.App;

public sealed partial class MainWindow
{
    private ComposerPane? Editor => EditorHost.Content as ComposerPane;
    private bool _changingAccount;
    private bool _openingEditor;
    private bool _closingWindow;
    private int _draftRead;

    private void OnDetailSizeChanged(object sender, SizeChangedEventArgs e) => SizeEditor();

    private void SizeEditor()
    {
        bool full = _workspace.Detail.Current is null;
        DetailContentRow.Height = new GridLength(full ? 0 : 1, full ? GridUnitType.Pixel : GridUnitType.Star);
        // Leave room for the thread and fit the normal reply form (320 DIP) even
        // on a short window. A longer form scrolls between its header and actions.
        double height = DetailPane.ActualHeight;
        EditorHost.MaxHeight = full ? height : Math.Clamp(320, height * 0.55, height * 0.70);
    }

    private async void OnComposeRequested(PostItem? target, bool quote)
    {
        if (_workspace.Account is not { } account || _changingAccount || _openingEditor ||
            ShellRoot.Visibility != Visibility.Visible || DialogOpen()) return;
        if (target is not null && (target.Account.Did != account.Did ||
            (!quote && target.ReplyTarget is null) || string.IsNullOrWhiteSpace(target.Cid)))
        {
            ToastCenter.Shared.Show(RootGrid.XamlRoot, "投稿先を確認できませんでした");
            return;
        }
        var post = quote && target is not null
            ? new PostDraft("", Quote: new StrongRef(target.Id, target.Cid))
            : new PostDraft("", Reply: target?.ReplyTarget);
        if (Editor is { } current && current.Vm.Post.Quote == post.Quote && current.Vm.Post.Reply == post.Reply
            && !current.Vm.HasPending)
        {
            HideSettings();
            if (post.Reply is not null) _workspace.OpenConversation(target!.Id, target.AuthorDisplayName);
            current.FocusEditor();
            return;
        }
        var label = target is null ? null : $"{target.AuthorDisplayName}  @{target.AuthorHandle}\n{target.Body}";
        var draft = new SavedDraft(Guid.NewGuid(), account.Did, post, label);
        await OpenEditorAsync(account, draft, target);
    }

    private bool DialogOpen() =>
        VisualTreeHelper.GetOpenPopupsForXamlRoot(RootGrid.XamlRoot).Any(p => p.Child is ContentDialog);

    private async Task OpenEditorAsync(IAccountClient account, SavedDraft draft, PostItem? target = null)
    {
        if (_changingAccount || _openingEditor || _closingWindow || account != _workspace.Account ||
            account.Did != draft.Did || ShellRoot.Visibility != Visibility.Visible) return;
        _openingEditor = true;
        try
        {
            if (draft.Revision > 0)
            {
                if (FocusExistingEditor(draft)) return;
                draft = await App.Drafts.ReadAsync(account.Did, draft.Id);
                if (FocusExistingEditor(draft)) return;
            }
            if (account != _workspace.Account || !await CloseComposerAsync()) return;
            if (account != _workspace.Account || _changingAccount || !OpenWindows.Contains(this) ||
                ShellRoot.Visibility != Visibility.Visible || FocusExistingEditor(draft)) return;
            HideSettings();
            if (draft.Post.Reply is { } reply)
                _workspace.OpenConversation(reply.Parent.Uri, target?.AuthorDisplayName ?? draft.TargetLabel?.Split('\n')[0] ?? "会話");
            else
                _workspace.Detail.Close();

            if (ContentHost.Visibility == Visibility.Visible)
                _returnFocus = FocusManager.GetFocusedElement(RootGrid.XamlRoot) as UIElement;
            var vm = new ComposerViewModel(account, App.Drafts, draft);
            var photo = draft.Post.Quote is not null && target is { IsSensitive: false } ? target.Images.FirstOrDefault() : null;
            var editor = new ComposerPane(this, vm, AccountHandle.Text, AccountAvatar.ProfilePicture, photo);
            editor.CloseRequested += async () => { if (Editor == editor) await CloseComposerAsync(); };
            editor.DraftsChanged += () => RefreshDraftCounts(vm.Did);
            editor.Posted += () => OnPosted(editor);
            EditorHost.Content = editor;
            EditorHost.Visibility = Visibility.Visible;
            UpdateLayout();
        }
        catch (Exception ex)
        {
            AppLog.Write("open draft failed", ex);
            ToastCenter.Shared.Show(RootGrid.XamlRoot, "下書きを開けませんでした");
            RefreshDraftCounts(account.Did);
        }
        finally { _openingEditor = false; }
    }

    private static bool FocusExistingEditor(SavedDraft draft)
    {
        var other = OpenWindows.Find(w => w.Editor?.Vm.Id == draft.Id && w._workspace.AccountDid == draft.Did);
        if (other is null) return false;
        other.Activate();
        other.HideSettings();
        other.Editor?.FocusEditor();
        return true;
    }

    private async Task<bool> CloseComposerAsync()
    {
        if (Editor is not { } editor) return true;
        if (!editor.Vm.IsClosed && (DialogOpen() || !await editor.TryCloseAsync())) return false;
        if (Editor != editor) return false;
        EditorHost.Content = null;
        EditorHost.Visibility = Visibility.Collapsed;
        UpdateLayout();
        if (_workspace.Detail.Current is null) RestoreRowFocus();
        RefreshDraftCounts(editor.Vm.Did);
        return true;
    }

    private void RestoreRowFocus()
    {
        if (_overlay) _returnFocus?.Focus(FocusState.Programmatic);
        _returnFocus = null;
    }

    private async void OnPosted(ComposerPane editor)
    {
        if (Editor != editor || editor.Vm.Did != _workspace.AccountDid) return;
        if (!await CloseComposerAsync()) return;
        ToastCenter.Shared.Show(RootGrid.XamlRoot, editor.Vm.ErrorMessage ?? "投稿しました");
        if (ContentHost.Content is FeedView feed) await feed.Vm.PollAsync();
        if (_workspace.AccountDid == editor.Vm.Did && DetailHost.Content is ConversationPane pane) await pane.ReloadAsync();
    }

    private void OnWindowClosing(AppWindow sender, AppWindowClosingEventArgs e)
    {
        if (Editor is null) return;
        e.Cancel = true;
        ScheduleWindowClose();
    }

    private void ScheduleWindowClose()
    {
        if (_closingWindow || DialogOpen()) return;
        _closingWindow = true;
        DispatcherQueue.TryEnqueue(async () =>
        {
            try
            {
                if (await CloseComposerAsync()) Close();
            }
            finally { _closingWindow = false; }
        });
    }

    private static void RefreshDraftCounts(string did)
    {
        foreach (var window in OpenWindows.Where(w => w._workspace.AccountDid == did))
            _ = window.LoadDraftsAsync(did);
    }

    private async Task<IReadOnlyList<SavedDraft>?> LoadDraftsAsync(string did)
    {
        int read = ++_draftRead;
        try
        {
            var drafts = await App.Drafts.ListAsync(did);
            if (read != _draftRead || _workspace.AccountDid != did || !OpenWindows.Contains(this)) return null;
            DraftsCount.Text = drafts.Count > 0 ? drafts.Count.ToString() : "";
            var title = $"下書き {drafts.Count}件";
            ToolTipService.SetToolTip(DraftsButton, title);
            AutomationProperties.SetName(DraftsButton, title);
            return drafts;
        }
        catch
        {
            if (read == _draftRead && _workspace.AccountDid == did)
            {
                DraftsCount.Text = "!";
                ToastCenter.Shared.Show(RootGrid.XamlRoot, "下書きを読み込めませんでした");
            }
            return null;
        }
    }

    private async void OnDraftsClick(object sender, RoutedEventArgs e)
    {
        if (_workspace.Account is not { } account || _changingAccount) return;
        var drafts = await LoadDraftsAsync(account.Did);
        if (drafts is null || account != _workspace.Account) return;
        if (drafts.Count == 0)
        {
            ToastCenter.Shared.Show(RootGrid.XamlRoot, "下書きはありません");
            return;
        }
        var menu = new MenuFlyout();
        foreach (var draft in drafts)
        {
            var kind = draft.Pending is not null ? "結果未確認" : draft.Post.Reply is not null ? "返信"
                : draft.Post.Quote is not null ? "引用" : "投稿";
            var summary = draft.Post.Text.ReplaceLineEndings(" ").Trim();
            if (summary.Length == 0) summary = draft.TargetLabel?.Split('\n')[0] ?? draft.Post.Video?.Filename
                ?? (draft.Post.Images is { Count: > 0 } images ? $"画像 {images.Count}枚" : "本文なし");
            var text = new StringInfo(summary);
            if (text.LengthInTextElements > 32) summary = text.SubstringByTextElements(0, 32) + "…";
            var item = new MenuFlyoutItem { Text = $"{kind}　{summary}" };
            item.Click += async (_, _) => await OpenEditorAsync(account, draft);
            menu.Items.Add(item);
        }
        menu.ShowAt(DraftsButton);
    }
}
