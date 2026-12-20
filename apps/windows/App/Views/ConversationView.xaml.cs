using System;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.System;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;

namespace YoruMimizuku.App.Views;

public sealed partial class ConversationView : UserControl
{
    private Services.AppSettings DisplaySettings => Services.AppSettings.Shared;
    private readonly ThreadViewModel _vm;
    private readonly ConversationPage _page;
    private readonly WorkspaceViewModel _workspace;

    public ConversationView(ThreadViewModel vm, ConversationPage page, WorkspaceViewModel workspace)
    {
        _vm = vm;
        _page = page;
        _workspace = workspace;
        InitializeComponent();
        KeyDown += OnConversationKeyDown;
        // The timeline's s key flips the page's state while this view is shown.
        // Loaded can repeat, so unsubscribe first.
        Loaded += (_, _) =>
        {
            _page.RevealsMediaChanged -= RenderMedia;
            _page.RevealsMediaChanged += RenderMedia;
        };
        Unloaded += (_, _) => _page.RevealsMediaChanged -= RenderMedia;
    }

    public async Task LoadAsync()
    {
        Spinner.IsActive = true;
        await _vm.LoadAsync();
        Spinner.IsActive = false;
        Render();
        RenderReplies();
    }

    private void Render()
    {
        var post = _vm.Focused;
        if (post is null) return;
        FocusedAuthor.Text = post.AuthorDisplayName;
        FocusedHandle.Text = "@" + post.AuthorHandle;
        FocusedTime.Text = post.RelativeTime;
        PostBody.Fill(FocusedBody, post.Segments, _workspace);
        FocusedAvatar.ProfilePicture = post.AvatarUrl is { Length: > 0 } url ? new BitmapImage(new Uri(url)) : null;
        Actions.Bind(post, _workspace);
        FocusedCard.ContextFlyout = Actions.Menu();
        RenderMedia();

        if (post.ReplyParent is { } parent)
        {
            ParentAuthor.Text = parent.AuthorDisplayName;
            PostBody.Fill(ParentBody, parent.Segments, _workspace);
            ParentCard.Tag = parent;
            var menu = new MenuFlyout();
            if (parent.CopyText.Length > 0)
            {
                var text = new MenuFlyoutItem { Text = "本文をコピー" };
                text.Click += (_, _) => PostActions.Copy(parent.CopyText, XamlRoot, "本文をコピーしました");
                menu.Items.Add(text);
            }
            var link = new MenuFlyoutItem { Text = "リンクをコピー" };
            link.Click += async (_, _) =>
            {
                if ((await App.Client.PostPermalinkAsync(parent.Id, parent.AuthorHandle)).Url is { } url)
                    PostActions.Copy(url, XamlRoot, "リンクをコピーしました");
            };
            menu.Items.Add(link);
            ParentCard.ContextFlyout = menu;
            ParentCard.Visibility = Visibility.Visible;
        }
        else
        {
            ParentCard.Visibility = Visibility.Collapsed;
        }
    }

    // -- Focused post media --

    /// Mirrors the macOS ConversationView: a labeled post shows its warning with
    /// 表示する / 隠す and keeps its media hidden until revealed; images stack at full
    /// width with their alt text under them, and the video poster opens the post in
    /// the browser, as in the feed.
    private void RenderMedia()
    {
        MediaHost.Children.Clear();
        if (_vm.Focused is not { } post || !(post.HasImages || post.HasVideo))
        {
            MediaWarningBar.Visibility = Visibility.Collapsed;
            MediaHost.Visibility = Visibility.Collapsed;
            return;
        }

        var revealed = !post.IsSensitive || _page.RevealsMedia;
        MediaWarningBar.Visibility = post.IsSensitive ? Visibility.Visible : Visibility.Collapsed;
        MediaWarningText.Text = post.MediaWarning == "graphic" ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）";
        MediaRevealButton.Content = _page.RevealsMedia ? "隠す" : "表示する";
        MediaHost.Visibility = revealed ? Visibility.Visible : Visibility.Collapsed;
        if (!revealed) return;

        foreach (var image in post.Images)
        {
            if (!Uri.TryCreate(image.FullsizeUrl ?? image.ThumbUrl, UriKind.Absolute, out var url)) continue;
            var tile = new Grid();
            tile.Children.Add(new Image { Source = new BitmapImage(url), Stretch = Stretch.Uniform });
            if (!string.IsNullOrWhiteSpace(image.Alt)) tile.Children.Add(FeedView.AltButton(image.Alt));
            tile.Tapped += async (_, e) =>
            {
                if (!PostBody.IsRowTap(tile, e)) return;
                var full = new ContentDialog
                {
                    XamlRoot = XamlRoot,
                    Content = new Image { Source = new BitmapImage(url), Stretch = Stretch.Uniform },
                    CloseButtonText = "閉じる"
                };
                await Services.ThemeService.ShowAsync(full);
            };
            MediaHost.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(Core.DesignMetrics.MediaCornerRadius),
                BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Left,
                Child = tile
            });
        }

        if (post.HasVideo && Uri.TryCreate(post.Video!.ThumbUrl, UriKind.Absolute, out var thumb))
        {
            var poster = new Grid();
            poster.Children.Add(new Image { Source = new BitmapImage(thumb), Stretch = Stretch.Uniform });
            poster.Children.Add(new Border
            {
                Width = 52,
                Height = 52,
                CornerRadius = new CornerRadius(26),
                Background = new SolidColorBrush(Microsoft.UI.Colors.Black) { Opacity = 0.55 },
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = new FontIcon
                {
                    Glyph = "",
                    FontSize = 22,
                    Foreground = new SolidColorBrush(Microsoft.UI.Colors.White)
                }
            });
            var border = new Border
            {
                CornerRadius = new CornerRadius(Core.DesignMetrics.MediaCornerRadius),
                BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Left,
                Child = poster
            };
            border.Tapped += async (_, e) => { e.Handled = true; await PostActions.OpenAsync(post); };
            ToolTipService.SetToolTip(border, "ブラウザで開く");
            MediaHost.Children.Add(border);
        }
    }

    private void OnMediaRevealClick(object sender, RoutedEventArgs e) => _page.RevealsMedia = !_page.RevealsMedia;

    private void OnFocusedAvatarTapped(object sender, TappedRoutedEventArgs e)
    {
        if (_vm.Focused is { } post)
        {
            e.Handled = true;
            _workspace.OpenAuthor(post);
        }
    }

    /// The parent and every reply re-anchor the pane: each opens its own conversation
    /// in place of this one, as on macOS.
    private void OnParentAuthorTapped(object sender, TappedRoutedEventArgs e)
    {
        if (ParentCard.Tag is not ReplyParentDto parent) return;
        e.Handled = true;
        _workspace.OpenAuthor(parent.AuthorDid ?? parent.AuthorHandle, parent.AuthorHandle, parent.AuthorDisplayName, parent.AvatarUrl);
    }

    private void OnParentTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is Border { Tag: ReplyParentDto parent } row && PostBody.IsRowTap(row, e))
        {
            _workspace.OpenConversation(parent.Id, parent.AuthorDisplayName);
        }
    }

    // -- Descendant reply tree --

    /// Render the conversation's child reply tree below the focused post,
    /// mirroring the macOS ConversationView: each reply is indented by depth,
    /// carries a left connector line, and opens its own conversation when tapped.
    public void RemoveDeleted(string id)
    {
        foreach (var child in RepliesHost.Children)
            if (child is Border { Tag: PostItem post } row && post.Id == id) row.Visibility = Visibility.Collapsed;
        if (ParentCard.Tag is ReplyParentDto parent && parent.Id == id) ParentCard.Visibility = Visibility.Collapsed;
    }

    private void RenderReplies()
    {
        RepliesHost.Children.Clear();
        foreach (var node in _vm.ReplyTree) AddReplyNode(node);
    }

    private void AddReplyNode(ThreadNodeDto node)
    {
        RepliesHost.Children.Add(BuildReplyRow(node));
        foreach (var child in node.Replies) AddReplyNode(child);
    }

    private FrameworkElement BuildReplyRow(ThreadNodeDto node)
    {
        var post = new PostItem(node.Post, _vm.Account, _vm.ReadAt);
        var content = new StackPanel { Spacing = 2 };

        // Avatar, name and handle, then the time in its own column so a long name
        // is cut off instead of the time.
        var header = new Grid { ColumnSpacing = 6 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var avatar = new PersonPicture
        {
            Width = 24,
            Height = 24,
            ProfilePicture = node.Post.AvatarUrl is { Length: > 0 } a ? new BitmapImage(new Uri(a)) : null
        };
        header.Children.Add(avatar);
        var names = new StackPanel { Spacing = 1, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        avatar.Tapped += OpenAuthor;
        names.Tapped += OpenAuthor;
        void OpenAuthor(object sender, TappedRoutedEventArgs e)
        {
            e.Handled = true;
            _workspace.OpenAuthor(post);
        }
        names.Children.Add(new TextBlock
        {
            Text = node.Post.AuthorDisplayName,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = (Brush)Application.Current.Resources["AppTextBrush"],
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            VerticalAlignment = VerticalAlignment.Center
        });
        names.Children.Add(new TextBlock
        {
            Text = "@" + node.Post.AuthorHandle,
            TextTrimming = TextTrimming.CharacterEllipsis,
            FontSize = 12,
            Foreground = (Brush)Application.Current.Resources["AppSecondaryTextBrush"],
            VerticalAlignment = VerticalAlignment.Center
        });
        Grid.SetColumn(names, 1);
        header.Children.Add(names);
        var time = new TextBlock
        {
            Text = Services.RelativeTime.Format(node.Post.CreatedAt),
            FontSize = 12,
            FontFamily = new FontFamily("Consolas"),
            Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"],
            VerticalAlignment = VerticalAlignment.Center
        };
        Grid.SetColumn(time, 2);
        header.Children.Add(time);
        content.Children.Add(header);
        // Selection off: a selectable RichTextBlock takes the press, so a tap on the
        // text would not reach the row.
        var body = new RichTextBlock { TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = false };
        PostBody.Fill(body, node.Post.Segments, _workspace);
        content.Children.Add(body);
        var actions = new PostActions();
        actions.Bind(post, _workspace);
        content.Children.Add(actions);

        // A Border, not a Button: a Button captures the pointer, so the links in the
        // body would never get their click.
        var row = new Border
        {
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
            BorderThickness = new Thickness(1, 0, 0, 0),
            Tag = post,
            ContextFlyout = actions.Menu(),
            Margin = new Thickness(Math.Min(node.Depth, 5) * 16, 0, 0, 0),
            Padding = new Thickness(10, 4, 4, 4),
            Child = content
        };
        HighlightOnHover(row);
        row.Tapped += (_, e) =>
        {
            if (PostBody.IsRowTap(row, e)) _workspace.OpenConversation(post.Id, post.AuthorDisplayName);
        };
        return row;
    }

    private static void HighlightOnHover(Border row)
    {
        var idle = row.Background;
        row.PointerEntered += (_, _) => row.Background = (Brush)Application.Current.Resources["AppRowHoverBrush"];
        row.PointerExited += (_, _) => row.Background = idle;
    }

    private async void OnConversationKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (PostBody.Editing(XamlRoot)) return;
        // The plain keys only: Ctrl+F belongs to the window's search box.
        if (IsKeyDown(VirtualKey.Control) || IsKeyDown(VirtualKey.Menu)) return;
        switch (e.Key)
        {
            // f likes, as in the timeline (l there opens the post's links).
            case VirtualKey.F:
                await ToggleFocusedLikeAsync();
                e.Handled = true;
                break;
            case VirtualKey.O:
                await OpenFocusedPermalinkAsync();
                e.Handled = true;
                break;
        }
    }

    private static bool IsKeyDown(VirtualKey key) =>
        Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(key)
            .HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);

    private async Task ToggleFocusedLikeAsync()
    {
        if (_vm.Focused is null) return;
        await _vm.Focused.ToggleLikeAsync();
    }

    private async Task OpenFocusedPermalinkAsync()
    {
        if (_vm.Focused is { } post) await PostActions.OpenAsync(post);
    }

}
