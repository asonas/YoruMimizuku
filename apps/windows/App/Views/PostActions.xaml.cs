using System;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.System;
using YoruMimizuku.App.Services;
using YoruMimizuku.App.ViewModels;

namespace YoruMimizuku.App.Views;

/// <summary>The same actions in a feed, the thread anchor and each reply.</summary>
public sealed partial class PostActions : UserControl
{
    private PostItem? _post;
    private WorkspaceViewModel? _workspace;

    public PostActions()
    {
        InitializeComponent();
        Loaded += (_, _) => Observe();
        Unloaded += (_, _) => StopObserving();
    }

    public void Bind(PostItem post, WorkspaceViewModel workspace)
    {
        StopObserving();
        _post = post;
        _workspace = workspace;
        if (IsLoaded) Observe();
        else Render();
    }

    private void Observe()
    {
        if (_post is null) return;
        StopObserving();
        _post.Actions.Like.Changed += Render;
        _post.Actions.Repost.Changed += Render;
        Render();
    }

    private void StopObserving()
    {
        if (_post is null) return;
        _post.Actions.Like.Changed -= Render;
        _post.Actions.Repost.Changed -= Render;
    }

    private void Render()
    {
        if (_post is not { } post) return;
        ReplyCount.Text = post.ReplyCount.ToString();
        AutomationProperties.SetName(Reply, $"返信、{post.ReplyCount} 件");
        RepostCount.Text = post.RepostCount.ToString();
        Repost.Foreground = (Brush)Application.Current.Resources[post.IsReposted ? "AppRepostBrush" : "AppTertiaryTextBrush"];
        Reposted.Visibility = post.IsReposted ? Visibility.Visible : Visibility.Collapsed;
        RepostItem.Text = post.RepostActionText;
        RepostItem.IsEnabled = !post.IsSendingRepost;
        AutomationProperties.SetName(Repost, $"{post.RepostActionText}、{post.RepostCount} 件、または引用して投稿");
        AutomationProperties.SetItemStatus(Repost, post.IsReposted ? "リポスト済み" : "未リポスト");
        Like.IsEnabled = !post.Actions.Like.IsSending;
        Heart.Glyph = post.LikeGlyph;
        Like.Foreground = (Brush)Application.Current.Resources[post.IsLiked ? "AppLikeBrush" : "AppTertiaryTextBrush"];
        LikeCount.Text = post.LikeCount.ToString();
        AutomationProperties.SetName(Like, $"{post.LikeActionText}、{post.LikeCount} 件");
        AutomationProperties.SetItemStatus(Like, post.IsLiked ? "いいね済み" : "未選択");
        ToolTipService.SetToolTip(Like, post.LikeActionText);
    }

    private void OnReply(object sender, RoutedEventArgs e) => _workspace?.Compose(_post, false);
    private void OnQuote(object sender, RoutedEventArgs e) => _workspace?.Compose(_post, true);
    private async void OnLike(object sender, RoutedEventArgs e)
    {
        if (_post is { } post) await post.ToggleLikeAsync();
    }

    private async void OnRepost(object sender, RoutedEventArgs e)
    {
        if (_post is { } post) await RepostAsync(post, XamlRoot);
    }

    private async void OnLink(object sender, RoutedEventArgs e)
    {
        if (_post is { } post) await CopyLinkAsync(post, XamlRoot);
    }

    private void OnMore(object sender, RoutedEventArgs e) => Menu().ShowAt((Button)sender);

    public MenuFlyout Menu(Action? select = null)
    {
        var menu = new MenuFlyout();
        menu.Opening += (_, _) =>
        {
            menu.Items.Clear();
            if (_post is not { } post || _workspace is not { } workspace || workspace.AccountDid != post.Account.Did) return;
            select?.Invoke();
            var root = XamlRoot;
            void Add(string text, Action action, string shortcut = "", bool enabled = true)
            {
                var item = new MenuFlyoutItem { Text = text, KeyboardAcceleratorTextOverride = shortcut, IsEnabled = enabled };
                item.Click += (_, _) => action();
                menu.Items.Add(item);
            }

            if (select is not null)
            {
                Add("返信", () => workspace.Compose(post, false), "Ctrl+Enter");
                Add(post.RepostActionText, async () => await RepostAsync(post, root), "Ctrl+Shift+R", !post.IsSendingRepost);
                Add("引用して投稿", () => workspace.Compose(post, true), "Shift+R");
                Add(post.LikeActionText, async () => await post.ToggleLikeAsync(), "F", !post.Actions.Like.IsSending);
                menu.Items.Add(new MenuFlyoutSeparator());
                Add("リンクをコピー", async () => await CopyLinkAsync(post, root), "Ctrl+Shift+C");
            }
            if (post.CopyText.Length > 0) Add("本文をコピー", () => Copy(post.CopyText, root, "本文をコピーしました"));
            Add("ブラウザで開く", async () => await OpenAsync(post));
            Add("レコードを表示", () => workspace.OpenRecord(post), "Ctrl+Alt+I");
            if (post.AuthorDid is not { } did) return;
            menu.Items.Add(new MenuFlyoutSeparator());
            var lists = new MenuFlyoutSubItem { Text = "リストに追加" };
            menu.Items.Add(lists);
            ListMembershipMenu.Attach(menu, lists, post.Account.ListMembership, did, post.AuthorHandle);
            if (post.IsOwnPost) Add("削除", () => workspace.Delete(post));
            else if (did != post.Account.Did)
                Add("この人をミュート", async () => await MuteAsync(workspace, root, did, post.AuthorHandle));
        };
        return menu;
    }

    public static async Task MuteAsync(WorkspaceViewModel workspace, XamlRoot origin, string did, string handle)
    {
        if (workspace.Account is not { } account || account.Did == did) return;
        var muted = workspace.Muted;
        try
        {
            await account.MuteActorAsync(did);
            muted.Mute(did);
            ToastCenter.Shared.Show(origin, $"@{handle} をミュートしました");
        }
        catch (Exception ex)
        {
            AppLog.Write("mute failed", ex);
            ToastCenter.Shared.Show(origin, "ミュートできませんでした");
        }
    }

    public static async Task RepostAsync(PostItem post, XamlRoot root)
    {
        if (post.IsSendingRepost) return;
        if (!post.IsReposted)
        {
            await post.SetRepostAsync(true);
            return;
        }
        if (Microsoft.UI.Xaml.Media.VisualTreeHelper.GetOpenPopupsForXamlRoot(root).Any(p => p.Child is ContentDialog)) return;
        var confirm = new ContentDialog
        {
            XamlRoot = root,
            Title = "リポストを取り消しますか？",
            PrimaryButtonText = "取り消す",
            CloseButtonText = "キャンセル",
            DefaultButton = ContentDialogButton.Close
        };
        if (await ThemeService.ShowAsync(confirm) == ContentDialogResult.Primary) await post.SetRepostAsync(false);
    }

    public static async Task CopyLinkAsync(PostItem post, XamlRoot root)
    {
        if ((await App.Client.PostPermalinkAsync(post.Id, post.AuthorHandle)).Url is { Length: > 0 } url)
            Copy(url, root, "リンクをコピーしました");
    }

    internal static void Copy(string text, XamlRoot root, string message)
    {
        var data = new DataPackage();
        data.SetText(text);
        Clipboard.SetContent(data);
        ToastCenter.Shared.Show(root, message);
    }

    public static Task OpenAsync(PostItem post) => OpenAsync(post.Id, post.AuthorHandle);

    internal static async Task OpenAsync(string id, string handle)
    {
        var link = await App.Client.PostPermalinkAsync(id, handle);
        if (Uri.TryCreate(link.Url, UriKind.Absolute, out var uri)) await Launcher.LaunchUriAsync(uri);
    }
}
