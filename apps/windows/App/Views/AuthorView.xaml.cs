using System;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;

namespace YoruMimizuku.App.Views;

public sealed partial class AuthorView : UserControl
{
    private readonly AuthorViewModel _vm;
    private readonly IAccountClient _account;
    private readonly WorkspaceViewModel _workspace;
    private FeedView? _feed;
    private AuthorMediaViewModel? _media;
    private ScrollViewer? _mediaScroll;
    private Task? _profileLoad;
    private MenuFlyout? _copyMenu;

    public AuthorView(AuthorViewModel vm, IAccountClient account, WorkspaceViewModel workspace)
    {
        _vm = vm;
        _account = account;
        _workspace = workspace;
        InitializeComponent();
        AuthorTabs.SelectionChanged += OnTabChanged;
        Loaded += (_, _) => _workspace.Muted.AuthorMuted += OnMuted;
        Unloaded += (_, _) =>
        {
            _workspace.Muted.AuthorMuted -= OnMuted;
            _copyMenu?.Hide();
        };
        RenderHeader();
    }

    public async Task LoadAsync()
    {
        _feed = new FeedView(_vm.FeedFor(_account, _workspace.Muted), _workspace);
        FeedHost.Content = _feed;
        _ = _feed.LoadAsync();
        _profileLoad = _vm.LoadProfileAsync(_account);
        await _profileLoad;
        if (!IsCurrent) return;
        RenderHeader();
    }

    private bool IsCurrent => _workspace.Account == _account &&
        _workspace.Detail.Current is AuthorPage page && ReferenceEquals(page.Author, _vm);

    public void Close()
    {
        _media?.Close();
        if (_mediaScroll is not null) _mediaScroll.ViewChanged -= OnMediaScrolled;
        _copyMenu?.Hide();
    }

    public void RemoveDeleted(string id)
    {
        _feed?.Vm.RemoveDeleted(id);
        _media?.RemoveDeleted(id);
        RenderStatus();
    }

    private void OnMuted(string did)
    {
        if (_media is null || _vm.Snapshot.CopyableDid != did) return;
        _media.Close();
        _media.Posts.Clear();
        RenderStatus();
    }

    private void OnCopyMenu(object sender, RoutedEventArgs e)
    {
        var profile = _vm.Snapshot;
        _copyMenu = new MenuFlyout();
        Add("ハンドル", profile.CopyableHandle);
        Add("DID", profile.CopyableDid);
        _copyMenu.ShowAt((Button)sender);

        void Add(string label, string? value)
        {
            var noun = label == "DID" ? "DID " : label;
            var item = new MenuFlyoutItem { Text = $"{label}    {value ?? "—"}", IsEnabled = value is not null };
            AutomationProperties.SetName(item, $"{noun}をコピー {value}");
            item.Click += (_, _) =>
            {
                if (!IsCurrent || value is null || _vm.Snapshot != profile) return;
                try { PostActions.Copy(value, XamlRoot, $"{noun}をコピーしました"); }
                catch (Exception) { Services.ToastCenter.Shared.Show(XamlRoot, "コピーできませんでした"); }
            };
            _copyMenu.Items.Add(item);
        }
    }

    public void ShowMore(FrameworkElement anchor)
    {
        if (_vm.Profile is not { } profile || _workspace.AccountDid != _account.Did) return;
        var flyout = new MenuFlyout();
        var lists = new MenuFlyoutSubItem { Text = "リストに追加" };
        flyout.Items.Add(lists);
        flyout.Opening += (_, _) => ListMembershipMenu.Attach(flyout, lists, _account.ListMembership, profile.Did, profile.Handle);
        if (profile.Did != _account.Did)
        {
            var mute = new MenuFlyoutItem { Text = "この人をミュート" };
            mute.Click += async (_, _) => await PostActions.MuteAsync(_workspace, XamlRoot, profile.Did, profile.Handle);
            flyout.Items.Add(mute);
        }
        flyout.ShowAt(anchor);
    }

    private void RenderHeader()
    {
        _copyMenu?.Hide();
        DisplayNameText.Text = _vm.HeaderName;
        HandleText.Text = _vm.HeaderHandle;
        if (_vm.HeaderAvatarUrl is { Length: > 0 } avatarUrl)
        {
            Avatar.ProfilePicture = new BitmapImage(new Uri(avatarUrl));
        }
        if (_vm.Bio is { Length: > 0 } bio)
        {
            BioText.Text = bio;
            BioText.Visibility = Visibility.Visible;
        }
        else
        {
            BioText.Visibility = Visibility.Collapsed;
        }
    }

    private async void OnTabChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        var media = sender.SelectedItem == MediaTab;
        FeedHost.Visibility = media ? Visibility.Collapsed : Visibility.Visible;
        MediaPanel.Visibility = media ? Visibility.Visible : Visibility.Collapsed;
        if (media && _media is null) await LoadMediaAsync();
        else if (media) CheckEndAfterLayout();
    }

    private async void OnRetryMedia(object sender, RoutedEventArgs e) => await LoadMediaAsync();

    private async Task LoadMediaAsync()
    {
        if (!IsCurrent || AuthorTabs.SelectedItem != MediaTab || _media is { IsLoading: true } or { CanLoadMore: false }) return;
        if (_media is null)
        {
            if (_vm.Snapshot.CopyableDid is null)
            {
                RenderStatus(resolving: true);
                if (_profileLoad is null || _profileLoad.IsCompleted) _profileLoad = _vm.LoadProfileAsync(_account);
                await _profileLoad;
                if (!IsCurrent || _media is not null || AuthorTabs.SelectedItem != MediaTab) return;
                RenderHeader();
            }
            if (_vm.Snapshot.CopyableDid is not { } did)
            {
                RenderStatus();
                return;
            }
            _media = new AuthorMediaViewModel(_account, did, _workspace.Muted);
            MediaTiles.ItemsSource = _media.Posts;
        }
        var loading = _media.LoadMoreAsync();
        RenderStatus();
        await loading;
        if (IsCurrent) RenderStatus();
    }

    private void RenderStatus(bool resolving = false)
    {
        var loading = resolving || _media is { IsLoading: true };
        var hasPosts = _media is { Posts.Count: > 0 };
        var failure = _media is null ? "プロフィールを読み込めませんでした" : _media.Failure;
        Grid.SetRow(MediaStatus, hasPosts ? 1 : 0);
        MediaStatus.Visibility = !hasPosts || failure is not null || loading ? Visibility.Visible : Visibility.Collapsed;
        MediaSpinner.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        MediaSpinner.IsActive = loading;
        MediaMessage.Text = loading ? "メディアを読み込み中…" : failure ?? "表示できるメディアはありません";
        MediaRetry.Visibility = !loading && failure is not null ? Visibility.Visible : Visibility.Collapsed;
        if (!loading && failure is null) CheckEndAfterLayout();
    }

    private void OnMediaSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (MediaTiles.ItemsPanelRoot is not ItemsWrapGrid panel || e.NewSize.Width <= 0) return;
        // The template is still collapsed at Loaded. Attach once the grid has a viewport.
        if (_mediaScroll is null && ViewTree.Find<ScrollViewer>(MediaTiles) is { } scroll)
        {
            _mediaScroll = scroll;
            scroll.ViewChanged += OnMediaScrolled;
        }
        double side = Math.Max(1, Math.Floor(e.NewSize.Width / 3));
        panel.ItemWidth = panel.ItemHeight = side;
        CheckEndAfterLayout();
    }

    private void CheckEndAfterLayout() =>
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, LoadIfAtEnd);

    private void OnMediaScrolled(object? sender, ScrollViewerViewChangedEventArgs args) => LoadIfAtEnd();

    private void LoadIfAtEnd()
    {
        // GridView realizes offscreen tiles in advance. Page on visibility, not realization.
        if (MediaPanel.Visibility == Visibility.Visible && MediaTiles.ActualHeight > 0 &&
            _media is { IsLoading: false, Failure: null, CanLoadMore: true } &&
            MediaTiles.ItemsPanelRoot is ItemsWrapGrid panel && panel.LastVisibleIndex >= _media.Posts.Count - 1)
            _ = LoadMediaAsync();
    }

    private void OnTileChanging(ListViewBase sender, ContainerContentChangingEventArgs args)
    {
        if (args.InRecycleQueue || args.Item is not PostDisplayDto post ||
            args.ItemContainer.ContentTemplateRoot is not Grid tile) return;
        tile.Children.Clear();
        var label = "閲覧注意のメディア";
        if (post.MediaWarning is not null)
        {
            tile.Children.Add(new TextBlock
            {
                Text = "閲覧注意", FontSize = 12, TextWrapping = TextWrapping.Wrap,
                Foreground = (Brush)Application.Current.Resources["AppErrorBrush"],
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            });
        }
        else
        {
            var first = post.Images.Count > 0 ? post.Images[0] : null;
            var url = first?.ThumbUrl ?? first?.FullsizeUrl ?? post.Video?.ThumbUrl;
            if (Uri.TryCreate(url, UriKind.Absolute, out var thumb))
                tile.Children.Add(new Image { Source = new BitmapImage(thumb) { DecodePixelWidth = 320 }, Stretch = Stretch.UniformToFill });
            bool video = post.Video is not null;
            label = video ? "動画" : post.Images.Count == 1 ? "画像" : $"画像 {post.Images.Count} 枚";
            if ((post.Video?.Alt ?? first?.Alt) is { Length: > 0 } alt) label += $"、{alt}";
            if (video || post.Images.Count > 1)
            {
                var badge = new Border
                {
                    Background = new SolidColorBrush(Microsoft.UI.Colors.Black) { Opacity = 0.6 },
                    CornerRadius = new CornerRadius(5), Margin = new Thickness(6), Padding = new Thickness(4),
                    HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top,
                    Child = new FontIcon
                    {
                        Glyph = video ? "\uE768" : "\uE8C8", FontSize = 13,
                        Foreground = new SolidColorBrush(Microsoft.UI.Colors.White),
                    },
                };
                AutomationProperties.SetAccessibilityView(badge, AccessibilityView.Raw);
                tile.Children.Add(badge);
            }
        }
        AutomationProperties.SetName(args.ItemContainer, label);
        ToolTipService.SetToolTip(tile, post.MediaWarning is null ? label : "閲覧注意のメディアです。投稿を開きます。");
    }

    private void OnMediaClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not PostDisplayDto post || !IsCurrent) return;
        if (post.MediaWarning is null && post.Video is null && post.Images.Count > 0)
            _workspace.OpenImages(post.Images, 0);
        else
            _workspace.OpenConversation(post.Id);
    }
}
