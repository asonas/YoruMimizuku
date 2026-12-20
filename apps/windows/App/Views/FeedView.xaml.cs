using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.System;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;
using DesignMetrics = YoruMimizuku.Core.DesignMetrics;
using TimelineLayout = YoruMimizuku.Core.TimelineLayout;
using TimelineMediaPlacement = YoruMimizuku.Core.TimelineMediaPlacement;

namespace YoruMimizuku.App.Views;

public sealed partial class FeedView : UserControl
{
    public static Thickness PostPadding => new(DesignMetrics.PostHorizontalPadding, 12, DesignMetrics.PostHorizontalPadding, 10);
    public static Thickness ContextMargin => new(DesignMetrics.AvatarSize + DesignMetrics.AvatarGap, 0, 0, 0);
    public static CornerRadius MediaRadius => new(DesignMetrics.MediaCornerRadius);

    public TimelineViewModel Vm { get; }
    private readonly WorkspaceViewModel _workspace;
    private readonly Core.MutedAuthors _muted;
    private readonly DispatcherTimer _refreshTimer = new() { Interval = TimeSpan.FromSeconds(30) };

    private List<string> _lightboxUrls = new();
    private int _lightboxIndex;

    public FeedView(TimelineViewModel vm, WorkspaceViewModel workspace)
    {
        Vm = vm;
        _workspace = workspace;
        _muted = workspace.Muted;
        InitializeComponent();
        var reading = new ReadingList<PostItem>(PostsList, Vm.Posts, post => post.RowKey, Vm.Reading);
        reading.NearEnd += async () => await Vm.LoadMoreAsync();
        _refreshTimer.Tick += async (_, _) => await Vm.PollAsync();
        Loaded += OnLoaded;
        Unloaded += (_, _) =>
        {
            _refreshTimer.Stop();
            _muted.AuthorMuted -= OnAuthorMuted;
        };
        KeyDown += OnFeedKeyDown;
        PreviewKeyDown += OnFeedPreviewKeyDown;
    }

    /// <summary>Add a timeline-specific action after 更新 and 投稿.</summary>
    public void AddCommand(AppBarButton button) => Commands.PrimaryCommands.Add(button);

    public async Task LoadAsync()
    {
        await Vm.LoadAsync();
        _hasLoaded = true;
        if (IsLoaded) _refreshTimer.Start();
    }

    // Polls only while on screen. A timeline loads before it is shown, so it starts
    // polling when it appears; a detail-pane page replaced before its load finished
    // never starts.
    private bool _hasLoaded;

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_hasLoaded) _refreshTimer.Start();
        _muted.AuthorMuted -= OnAuthorMuted;
        _muted.AuthorMuted += OnAuthorMuted;
        Vm.RemoveMutedPosts();
    }

    private void OnAuthorMuted(string did) => Vm.RemoveMutedPosts();

    // -- Rich text + images per realized row --

    private void OnContainerContentChanging(ListViewBase sender, ContainerContentChangingEventArgs args)
    {
        if (args.InRecycleQueue || args.Item is not PostItem post) return;
        if (args.ItemContainer?.ContentTemplateRoot is not FrameworkElement root) return;
        if (root.FindName("BodyRich") is RichTextBlock rich) PostBody.Fill(rich, post.Segments, _workspace);
        if (root.FindName("ContentLayout") is Grid layout) UpdateContentLayout(layout, post, layout.ActualWidth);
        if (root.FindName("VideoHost") is Border videoHost) PopulateVideo(videoHost, post);
        if (root.FindName("MediaCurtain") is Border curtain) PopulateCurtain(curtain, post);
        if (root.FindName("LinkCardHost") is Border cardHost) PopulateLinkCard(cardHost, post);
        if (root.FindName("QuoteHost") is Border quoteHost) PopulateQuote(quoteHost, post);
        if (root.FindName("Actions") is PostActions actions)
        {
            actions.Bind(post, _workspace);
            root.ContextFlyout = actions.Menu(() => PostsList.SelectedItem = post);
        }
    }

    private void OnContentLayoutSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (sender is Grid { Tag: PostItem post } layout && e.NewSize.Width != e.PreviousSize.Width)
            UpdateContentLayout(layout, post, e.NewSize.Width);
    }

    /// Mirrors macOS MediaReflowLayout: a row whose body-and-media region is at
    /// least TimelineLayout.ReflowThreshold wide puts the media column (images,
    /// video, link card) in a fixed rail on the right; otherwise it stacks under
    /// the body, up to 440 wide. Images are rebuilt only when the post or the media
    /// width changes, since a single image's height follows its width.
    private void UpdateContentLayout(Grid layout, PostItem post, double regionWidth)
    {
        if (layout.FindName("MediaColumn") is not StackPanel column ||
            layout.FindName("MediaHost") is not Grid media ||
            layout.FindName("ImagesHost") is not Grid images)
        {
            return;
        }

        var measured = regionWidth > 0;
        var wide = measured && post.HasReflowMedia &&
                   TimelineLayout.Placement(regionWidth) == TimelineMediaPlacement.Reflow;
        layout.ColumnSpacing = wide ? TimelineLayout.ColumnGap : 0;
        layout.ColumnDefinitions[1].Width = new GridLength(wide ? TimelineLayout.MediaRailWidth : 0);
        Grid.SetRow(column, wide ? 0 : 1);
        Grid.SetColumn(column, wide ? 1 : 0);

        var mediaWidth = wide ? TimelineLayout.MediaRailWidth : Math.Min(NarrowMediaMaxWidth, measured ? regionWidth : NarrowMediaMaxWidth);
        media.Width = post.HasImages ? mediaWidth : double.NaN;
        if (images.Tag is (string id, double width) && id == post.Id && Math.Abs(width - mediaWidth) < 0.5) return;
        images.Tag = (post.Id, mediaWidth);
        PopulateImages(images, post, mediaWidth);
    }

    private const double NarrowMediaMaxWidth = 440;

    private void PopulateImages(Grid host, PostItem post, double mediaWidth)
    {
        host.Children.Clear();
        host.ColumnDefinitions.Clear();
        host.RowDefinitions.Clear();
        var images = post.Images;
        if (images.Count == 0) return;

        var single = images.Count == 1;
        var columns = single ? 1 : 2;
        for (var c = 0; c < columns; c++) host.ColumnDefinitions.Add(new ColumnDefinition());
        var rows = (int)Math.Ceiling(images.Count / (double)columns);
        for (var r = 0; r < rows; r++) host.RowDefinitions.Add(new RowDefinition());

        var fullsizeUrls = images.Select(i => i.FullsizeUrl ?? i.ThumbUrl ?? "").ToList();

        for (var i = 0; i < images.Count; i++)
        {
            var image = images[i];
            var border = new Border
            {
                CornerRadius = MediaRadius,
                BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
                BorderThickness = new Thickness(1),
                Height = single ? TimelineLayout.SingleImageHeight(mediaWidth, image.AspectRatio) : 140,
                Background = (Brush)Application.Current.Resources["AppRowHoverBrush"]
            };
            if (TryUri(image.ThumbUrl, out var thumbUri))
            {
                // Top-anchored fill, so a tall image cropped to 5:4 keeps its top.
                var tile = new Grid
                {
                    Background = new ImageBrush
                    {
                        ImageSource = new BitmapImage(thumbUri),
                        Stretch = Stretch.UniformToFill,
                        AlignmentY = AlignmentY.Top
                    }
                };
                if (single && image.AspectRatio is { } ratio && TimelineLayout.IsTallCropped(ratio))
                {
                    tile.Children.Add(TallCropHint());
                }
                if (!string.IsNullOrWhiteSpace(image.Alt)) tile.Children.Add(AltButton(image.Alt));
                Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(tile, image.Alt.Length > 0 ? image.Alt : "画像を全体表示");
                border.Child = tile;
            }
            var index = i;
            border.Tapped += (sender, e) =>
            {
                if (PostBody.IsRowTap(border, e) && TryUri(fullsizeUrls[index], out _)) OpenLightbox(fullsizeUrls, index);
            };
            Grid.SetColumn(border, i % columns);
            Grid.SetRow(border, i / columns);
            host.Children.Add(border);
        }
    }

    /// The "全体表示" badge on a single image cut to 5:4: the lightbox shows all of it.
    internal static Button AltButton(string text)
    {
        var button = new Button
        {
            Content = "ALT", MinHeight = 28, MinWidth = 28, Margin = new Thickness(6),
            VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Left,
            Background = (Brush)Application.Current.Resources["AppFieldBrush"],
            Foreground = (Brush)Application.Current.Resources["AppTextBrush"],
            Flyout = new Flyout
            {
                Content = new ScrollViewer
                {
                    MaxHeight = 320, MaxWidth = 340,
                    Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true }
                }
            }
        };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(button, "画像の説明を表示");
        return button;
    }

    private static FrameworkElement TallCropHint()
    {
        var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
        label.Children.Add(new FontIcon
        {
            Glyph = "",
            FontSize = 10,
            Foreground = new SolidColorBrush(Microsoft.UI.Colors.White)
        });
        label.Children.Add(new TextBlock
        {
            Text = "全体表示",
            FontSize = 11,
            Foreground = new SolidColorBrush(Microsoft.UI.Colors.White)
        });
        return new Border
        {
            Background = new SolidColorBrush(Microsoft.UI.ColorHelper.FromArgb(150, 0, 0, 0)),
            CornerRadius = new CornerRadius(4),
            Padding = new Thickness(7, 3, 7, 3),
            Margin = new Thickness(6),
            HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Bottom,
            Child = label
        };
    }

    // -- External link preview card --

    /// Mirrors macOS PostRowView: a post with its own external embed renders the
    /// card directly; otherwise a bare link in a text-only post resolves its OGP
    /// preview lazily (image posts skip the fallback to keep rows tight). The host
    /// is tagged with the post id so a recycled container drops a stale fetch.
    private void PopulateLinkCard(Border host, PostItem post)
    {
        host.Child = null;
        host.Visibility = Visibility.Collapsed;
        host.Tag = post.Id;
        if (post.LinkCard is { } card)
        {
            host.Child = BuildLinkCard(card);
            host.Visibility = Visibility.Visible;
        }
        else if (post.Images.Count == 0 && post.FirstLinkUrl is { Length: > 0 } link)
        {
            _ = LoadOgpAsync(host, post.Id, link);
        }
    }

    private async Task LoadOgpAsync(Border host, string postId, string url)
    {
        LinkCardDto? card = null;
        try { card = await App.Client.OgpLoadAsync(url); } catch { /* no card */ }
        if (card is null) return;
        if (host.Tag as string != postId) return; // container recycled to another post
        host.Child = BuildLinkCard(card);
        host.Visibility = Visibility.Visible;
    }

    /// Builds the X-style large link card: a 1.91:1 hero image (when present) over
    /// a bordered text block with bold title, grey description, and a host line.
    private FrameworkElement BuildLinkCard(LinkCardDto card)
    {
        var stack = new StackPanel();

        if (TryUri(card.ThumbUrl, out var thumbUri))
        {
            stack.Children.Add(new Image
            {
                Source = new BitmapImage(thumbUri),
                Stretch = Stretch.UniformToFill,
                Height = 230,
                MaxWidth = 440
            });
            stack.Children.Add(new Border
            {
                Height = 1,
                Background = (Brush)Application.Current.Resources["AppHairlineBrush"]
            });
        }

        var text = new StackPanel { Spacing = 3, Padding = new Thickness(10, 8, 10, 8) };
        text.Children.Add(new TextBlock
        {
            Text = card.Title,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            Foreground = (Brush)Application.Current.Resources["AppTextBrush"],
            TextWrapping = TextWrapping.Wrap,
            MaxLines = 2,
            TextTrimming = TextTrimming.CharacterEllipsis
        });
        if (!string.IsNullOrEmpty(card.Description))
        {
            text.Children.Add(new TextBlock
            {
                Text = card.Description,
                FontSize = 12,
                Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"],
                TextWrapping = TextWrapping.Wrap,
                MaxLines = 2,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
        }
        if (!string.IsNullOrEmpty(card.Host))
        {
            var hostLine = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
            hostLine.Children.Add(new FontIcon
            {
                Glyph = "",
                FontSize = 11,
                Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"]
            });
            hostLine.Children.Add(new TextBlock
            {
                Text = card.Host,
                FontSize = 11,
                Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"],
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            text.Children.Add(hostLine);
        }
        stack.Children.Add(text);

        var border = new Border
        {
            CornerRadius = MediaRadius,
            BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
            BorderThickness = new Thickness(1),
            Background = (Brush)Application.Current.Resources["AppRowHoverBrush"],
            MaxWidth = 440,
            Child = stack
        };
        if (TryUri(card.Url, out var cardUri))
        {
            border.Tapped += async (_, e) => { e.Handled = true; await Launcher.LaunchUriAsync(cardUri); };
            ToolTipService.SetToolTip(border, card.Url);
        }
        return border;
    }

    // -- Video poster (no inline playback) --

    private void PopulateVideo(Border host, PostItem post)
    {
        host.Child = null;
        host.Visibility = Visibility.Collapsed;
        if (!post.HasVideo) return;
        host.Child = BuildVideoPoster(post);
        host.Visibility = Visibility.Visible;
    }

    /// Mirrors macOS VideoPosterView: the poster image with a centered play badge;
    /// clicking opens the post in the browser (inline playback is post-1.0).
    private FrameworkElement BuildVideoPoster(PostItem post)
    {
        var grid = new Grid { MaxWidth = 440 };
        if (TryUri(post.Video!.ThumbUrl, out var thumb))
        {
            grid.Children.Add(new Image
            {
                Source = new BitmapImage(thumb),
                Stretch = Stretch.UniformToFill,
                MaxHeight = 280
            });
        }
        grid.Children.Add(new Border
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
            CornerRadius = MediaRadius,
            BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
            BorderThickness = new Thickness(1),
            MaxWidth = 440,
            Child = grid
        };
        border.Tapped += async (_, e) => { e.Handled = true; await PostActions.OpenAsync(post); };
        ToolTipService.SetToolTip(border, "ブラウザで開く");
        return border;
    }

    // -- Quote post (record embed) card --

    private void PopulateQuote(Border host, PostItem post)
    {
        host.Child = null;
        host.Visibility = Visibility.Collapsed;
        if (post.Quote is not { } quote) return;
        host.Child = BuildQuoteCard(quote);
        host.Visibility = Visibility.Visible;
    }

    /// Mirrors macOS QuoteCardView: a bordered card with a compact author line,
    /// the quoted body, and the quoted post's media; tapping opens its conversation.
    private FrameworkElement BuildQuoteCard(QuotedPostDto quote)
    {
        var content = new StackPanel { Spacing = 4, Padding = new Thickness(10, 8, 10, 8) };

        var author = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 5 };
        author.Children.Add(new PersonPicture
        {
            Width = 18,
            Height = 18,
            ProfilePicture = quote.AvatarUrl is { Length: > 0 } a ? new BitmapImage(new Uri(a)) : null
        });
        author.Children.Add(new TextBlock
        {
            Text = quote.AuthorDisplayName,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            FontSize = 12,
            VerticalAlignment = VerticalAlignment.Center
        });
        author.Children.Add(new TextBlock
        {
            Text = "@" + quote.AuthorHandle,
            FontSize = 11,
            Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"],
            VerticalAlignment = VerticalAlignment.Center,
            TextTrimming = TextTrimming.CharacterEllipsis
        });
        content.Children.Add(author);

        if (!string.IsNullOrEmpty(quote.Body))
        {
            content.Children.Add(new TextBlock
            {
                Text = quote.Body,
                Foreground = (Brush)Application.Current.Resources["AppBodyBrush"],
                TextWrapping = TextWrapping.Wrap,
                MaxLines = 6,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
        }

        if (quote.HeldBackMediaSummary is { } heldBack)
        {
            // Labeled media is named, not shown; the quoted post opens behind its curtain.
            content.Children.Add(new TextBlock
            {
                Text = heldBack,
                FontSize = 12,
                Foreground = (Brush)Application.Current.Resources["AppTertiaryTextBrush"],
                TextWrapping = TextWrapping.Wrap
            });
        }
        else if (quote.Video?.ThumbUrl is { Length: > 0 } && TryUri(quote.Video.ThumbUrl, out var qVideoThumb))
        {
            content.Children.Add(QuoteThumb(qVideoThumb, withPlayBadge: true));
        }
        else if (quote.Images.Count > 0)
        {
            var thumbs = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
            foreach (var image in quote.Images.Take(2))
            {
                if (TryUri(image.ThumbUrl, out var t)) thumbs.Children.Add(QuoteThumb(t, withPlayBadge: false));
            }
            if (thumbs.Children.Count > 0) content.Children.Add(thumbs);
        }

        var border = new Border
        {
            CornerRadius = MediaRadius,
            BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
            BorderThickness = new Thickness(1),
            Background = (Brush)Application.Current.Resources["AppRowHoverBrush"],
            MaxWidth = 440,
            Child = content,
            Tag = quote
        };
        border.Tapped += (_, e) =>
        {
            e.Handled = true;
            _workspace.OpenConversation(quote.Id, quote.AuthorDisplayName);
        };
        ToolTipService.SetToolTip(border, "@" + quote.AuthorHandle + " の会話を開く");
        return border;
    }

    private FrameworkElement QuoteThumb(Uri url, bool withPlayBadge)
    {
        var grid = new Grid { Width = 72, Height = 72 };
        grid.Children.Add(new Image { Source = new BitmapImage(url), Stretch = Stretch.UniformToFill });
        if (withPlayBadge)
        {
            grid.Children.Add(new FontIcon
            {
                Glyph = "",
                FontSize = 16,
                Foreground = new SolidColorBrush(Microsoft.UI.Colors.White),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });
        }
        return new Border
        {
            CornerRadius = new CornerRadius(6),
            BorderBrush = (Brush)Application.Current.Resources["AppHairlineBrush"],
            BorderThickness = new Thickness(1),
            Child = grid
        };
    }

    // -- Sensitive media curtain (tap to reveal) --

    /// Covers the post's media with a tap-to-reveal curtain when it carries an
    /// adult/graphic content label, the Windows analogue of the macOS blur. (WinUI
    /// has no cheap subtree blur, so the media is covered rather than blurred —
    /// equivalent gating.)
    private void PopulateCurtain(Border curtain, PostItem post)
    {
        var gated = post.IsSensitive && (post.HasImages || post.HasVideo);
        if (!gated)
        {
            curtain.Visibility = Visibility.Collapsed;
            curtain.Child = null;
            return;
        }

        var stack = new StackPanel
        {
            Spacing = 4,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        stack.Children.Add(new TextBlock
        {
            Text = post.MediaWarning == "graphic" ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）",
            FontSize = 12,
            FontWeight = Microsoft.UI.Text.FontWeights.Medium,
            Foreground = new SolidColorBrush(Microsoft.UI.Colors.White),
            HorizontalAlignment = HorizontalAlignment.Center
        });
        stack.Children.Add(new TextBlock
        {
            Text = "タップで表示",
            FontSize = 11,
            Foreground = new SolidColorBrush(Microsoft.UI.Colors.White) { Opacity = 0.8 },
            HorizontalAlignment = HorizontalAlignment.Center
        });
        curtain.Child = stack;
        curtain.Visibility = Visibility.Visible;
    }

    private void OnMediaCurtainTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is Border curtain)
        {
            e.Handled = true;
            curtain.Visibility = Visibility.Collapsed;
        }
    }

    // -- Lightbox --

    private void OpenLightbox(List<string> urls, int index)
    {
        if (urls.Count == 0) return;
        _lightboxUrls = urls;
        _lightboxIndex = Math.Clamp(index, 0, urls.Count - 1);
        ShowLightboxImage();
        Lightbox.Visibility = Visibility.Visible;
        Lightbox.Focus(FocusState.Programmatic);
    }

    private void ShowLightboxImage()
    {
        if (TryUri(_lightboxUrls[_lightboxIndex], out var uri))
        {
            LightboxImage.Source = new BitmapImage(uri);
        }
        LightboxPrev.Visibility = _lightboxIndex > 0 ? Visibility.Visible : Visibility.Collapsed;
        LightboxNext.Visibility = _lightboxIndex < _lightboxUrls.Count - 1 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnLightboxPrev(object sender, RoutedEventArgs e)
    {
        if (_lightboxIndex > 0) { _lightboxIndex--; ShowLightboxImage(); }
    }

    private void OnLightboxNext(object sender, RoutedEventArgs e)
    {
        if (_lightboxIndex < _lightboxUrls.Count - 1) { _lightboxIndex++; ShowLightboxImage(); }
    }

    private void OnLightboxClose(object sender, RoutedEventArgs e) => CloseLightbox();
    private void OnLightboxTapped(object sender, TappedRoutedEventArgs e) => CloseLightbox();
    private void CloseLightbox()
    {
        Lightbox.Visibility = Visibility.Collapsed;
        LightboxImage.Source = null;
    }

    // -- Scrolling / refresh / compose --

    private async void OnIncomingClick(object sender, RoutedEventArgs e)
    {
        if (!Vm.Reading.Return()) await Vm.AcceptAsync();
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e) => await Vm.AcceptAsync();
    private async void OnRetryClick(object sender, RoutedEventArgs e) => await Vm.RetryAsync();
    private void OnComposeClick(object sender, RoutedEventArgs e) => OpenComposer();

    /// The avatar drags its post's author onto a sidebar list.
    private void OnAvatarDragStarting(UIElement sender, DragStartingEventArgs args)
    {
        if (sender is FrameworkElement { Tag: PostItem { AuthorDid: { } did } post })
        {
            new DraggedAuthor(did, post.AuthorHandle).WriteTo(args.Data);
        }
        else
        {
            args.Cancel = true;
        }
    }

    private void OnAvatarTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: PostItem item })
        {
            e.Handled = true;
            _workspace.OpenAuthor(item);
        }
    }

    private void OnAuthorClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: PostItem item })
        {
            _workspace.OpenAuthor(item);
        }
    }

    private void OnReplyMarkerClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: PostItem { ReplyParent: { } parent } })
        {
            _workspace.OpenConversation(parent.Id, parent.AuthorDisplayName);
        }
    }

    private void OnRowTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is not Border { Tag: PostItem post } row || !PostBody.IsRowTap(row, e)) return;
        PostsList.SelectedItem = post;
        _workspace.OpenConversation(post.Id, post.AuthorDisplayName);
    }

    // -- Keyboard --

    /// The macOS 投稿 menu's shortcuts, with Ctrl for ⌘, on the post j/k selected.
    /// They are read before the list sees the key, since a list item takes Enter as a
    /// click and the selectable body takes Ctrl+C-like chords.
    private async void OnFeedPreviewKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (Lightbox.Visibility == Visibility.Visible || PostBody.Editing(XamlRoot)) return;
        if (!IsKeyDown(VirtualKey.Control))
        {
            if (e.Key == VirtualKey.Enter && e.OriginalSource is ListViewItem && FocusedPost is { } selected)
            {
                _workspace.OpenConversation(selected.Id, selected.AuthorDisplayName);
                e.Handled = true;
            }
            return;
        }
        var shift = IsKeyDown(VirtualKey.Shift);
        var alt = IsKeyDown(VirtualKey.Menu);
        Func<PostItem, Task>? command = (e.Key, shift, alt) switch
        {
            (VirtualKey.Enter, false, false) => OpenReplyComposer,
            (VirtualKey.R, true, false) => RepostOrConfirmUndoAsync,
            (VirtualKey.C, true, false) => CopyPermalinkAsync,
            // ⌥⌘I, with Ctrl for ⌘ and Alt for ⌥.
            (VirtualKey.I, false, true) => post => { _workspace.OpenRecord(post); return Task.CompletedTask; },
            _ => null,
        };
        if (command is null) return;
        e.Handled = true;
        if (FocusedPost is { } focused) await command(focused);
    }

    private async void OnFeedKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (PostBody.Editing(XamlRoot)) return;
        // The plain keys only: Ctrl+Shift+J/K and Ctrl+Shift+N belong to the window.
        if (IsKeyDown(VirtualKey.Control) || IsKeyDown(VirtualKey.Menu)) return;
        // While the lightbox covers the posts, the post keys would act on a post the
        // reader cannot see, as on macOS; only the lightbox's own keys work.
        var lightboxOpen = Lightbox.Visibility == Visibility.Visible;
        if (lightboxOpen && e.Key is not (VirtualKey.Escape or VirtualKey.Left or VirtualKey.Right)) return;
        switch (e.Key)
        {
            case VirtualKey.J:
                MoveFocusDown();
                e.Handled = true;
                break;
            case VirtualKey.K:
                MoveFocusUp();
                e.Handled = true;
                break;
            case VirtualKey.N:
                OpenComposer();
                e.Handled = true;
                break;
            case VirtualKey.F:
                await ToggleFocusedLikeAsync();
                e.Handled = true;
                break;
            case VirtualKey.R when IsKeyDown(VirtualKey.Shift):
                if (FocusedPost is { } quoted) await OpenQuoteComposer(quoted);
                e.Handled = true;
                break;
            case VirtualKey.R:
                if (FocusedPost is { } reposted) await RepostOrConfirmUndoAsync(reposted);
                e.Handled = true;
                break;
            case VirtualKey.L:
                if (FocusedPost is { } linked) await OpenLinksAsync(linked);
                e.Handled = true;
                break;
            case VirtualKey.S:
                if (FocusedPost is { IsSensitive: true } labeled && (labeled.HasImages || labeled.HasVideo))
                {
                    _workspace.ToggleMediaReveal(labeled);
                }
                e.Handled = true;
                break;
            case VirtualKey.O:
                await OpenFocusedPermalinkAsync();
                e.Handled = true;
                break;
            case VirtualKey.Escape:
                CloseLightbox();
                e.Handled = true;
                break;
            case VirtualKey.Left when Lightbox.Visibility == Visibility.Visible:
                OnLightboxPrev(this, new RoutedEventArgs());
                e.Handled = true;
                break;
            case VirtualKey.Right when Lightbox.Visibility == Visibility.Visible:
                OnLightboxNext(this, new RoutedEventArgs());
                e.Handled = true;
                break;
        }
    }

    private PostItem? FocusedPost => PostsList.SelectedItem as PostItem;

    private void MoveFocusDown()
    {
        if (Vm.Posts.Count == 0) return;
        var i = Math.Min(Vm.Posts.Count - 1, PostsList.SelectedIndex + 1);
        PostsList.SelectedIndex = i;
        PostsList.ScrollIntoView(Vm.Posts[i]);
    }

    private void MoveFocusUp()
    {
        if (Vm.Posts.Count == 0) return;
        var i = Math.Max(0, PostsList.SelectedIndex - 1);
        PostsList.SelectedIndex = i;
        PostsList.ScrollIntoView(Vm.Posts[i]);
    }

    private void OpenComposer() => _workspace.Compose();

    private Task OpenReplyComposer(PostItem item)
    {
        _workspace.Compose(item, false);
        return Task.CompletedTask;
    }

    private Task OpenQuoteComposer(PostItem item)
    {
        _workspace.Compose(item, true);
        return Task.CompletedTask;
    }

    private async Task ToggleFocusedLikeAsync()
    {
        if (FocusedPost is { } post) await post.ToggleLikeAsync();
    }

    private Task RepostOrConfirmUndoAsync(PostItem post) => PostActions.RepostAsync(post, XamlRoot);

    /// Open the post's links in the default browser, at most
    /// <c>PostDisplay.LinkOpenLimit</c> of them, and say so when there are none or more.
    private async Task OpenLinksAsync(PostItem post)
    {
        var origin = XamlRoot;
        if (post.WebLinks.Count == 0)
        {
            Services.ToastCenter.Shared.Show(origin, "リンクがありません");
            return;
        }
        foreach (var link in post.LinksToOpen)
        {
            if (Uri.TryCreate(link, UriKind.Absolute, out var uri)) await Launcher.LaunchUriAsync(uri);
        }
        if (post.WebLinks.Count > Core.PostDisplay.LinkOpenLimit)
        {
            Services.ToastCenter.Shared.Show(origin, $"リンクは最初の{Core.PostDisplay.LinkOpenLimit}件まで開きます");
        }
    }

    private async Task OpenFocusedPermalinkAsync()
    {
        if (FocusedPost is { } post) await PostActions.OpenAsync(post);
    }

    private Task CopyPermalinkAsync(PostItem post) => PostActions.CopyLinkAsync(post, XamlRoot);

    private static bool IsKeyDown(VirtualKey key) =>
        Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(key)
            .HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);

    private static bool TryUri(string? value, out Uri uri)
    {
        if (!string.IsNullOrEmpty(value) && Uri.TryCreate(value, UriKind.Absolute, out var parsed))
        {
            uri = parsed;
            return true;
        }
        uri = null!;
        return false;
    }

}
