using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;

namespace YoruMimizuku.App.ViewModels;

/// <summary>
/// Observable view model for one timeline/thread row. Wraps a
/// <see cref="PostDisplayDto"/> and applies optimistic like/repost state in place
/// (mirroring PostDisplay.applyOptimistic* in YoruMimizukuKit) before the network
/// round-trip confirms it.
/// </summary>
public sealed class PostItem : ObservableObject
{
    internal static Core.PostReactions Interactions { get; } = new();
    public Core.PostReactions.Actions Actions { get; }
    public IAccountClient Account { get; }
    public string RowKey { get; }
    public string Id { get; }
    public string Cid { get; }
    public string AuthorDisplayName { get; }
    public string AuthorHandle { get; }
    public string? AvatarUrl { get; }
    public string Body { get; }
    public string CopyText { get; }
    public IReadOnlyList<RichSegmentDto> Segments { get; }
    public string CreatedAt { get; }
    public string? ContextLabel { get; }
    public string? MediaWarning { get; }
    public IReadOnlyList<PostImageDto> Images { get; }
    public LinkCardDto? LinkCard { get; }
    public PostVideoDto? Video { get; }
    public QuotedPostDto? Quote { get; }
    public Core.ReplyTarget? ReplyTarget { get; }
    public ReplyParentDto? ReplyParent { get; }
    public int ReplyCount { get; }

    /// <summary>First web link in the body (link facets only), used to fetch an OGP
    /// preview card when the post carries no external embed of its own.</summary>
    public string? FirstLinkUrl =>
        Segments.FirstOrDefault(s => s.Kind == "link" && !string.IsNullOrEmpty(s.Url))?.Url;
    /// <summary>The post's web links: the body's links, then the link card, each once
    /// (the core's <c>PostDisplay.WebLinks</c>).</summary>
    public IReadOnlyList<string> WebLinks { get; }
    /// <summary>The links the l key opens, at most <c>PostDisplay.LinkOpenLimit</c>.</summary>
    public IEnumerable<string> LinksToOpen => WebLinks.Take(Core.PostDisplay.LinkOpenLimit);
    public bool HasImages => Images.Count > 0;
    public bool HasContext => !string.IsNullOrEmpty(ContextLabel);
    public bool IsReply => ReplyParent is not null;
    public bool HasVideo => Video?.ThumbUrl is { Length: > 0 };
    public bool HasQuote => Quote is not null;
    /// <summary>
    /// Whether a wide row has anything to move into the media rail: images, a video,
    /// or a link card (its own, or the OGP preview FeedView fetches for a bare link).
    /// </summary>
    public bool HasReflowMedia => HasImages || HasVideo || LinkCard is not null || (!HasImages && FirstLinkUrl is not null);
    /// <summary>Whether this post's media is gated behind a sensitive-content blur.</summary>
    public bool IsSensitive => !string.IsNullOrEmpty(MediaWarning);

    public string? AuthorDid { get; }
    public bool IsOwnPost => Services.AtUri.Repo(Id) == Account.Did && AuthorDid == Account.Did;
    public string RelativeTime => Services.RelativeTime.Format(CreatedAt);
    public string ReplyMarkerText => ReplyParent is { } p ? $"@{p.AuthorHandle} への返信" : "";
    public string AuthorHandleAt => "@" + AuthorHandle;

    public ImageSource? Avatar => AvatarUrl is { Length: > 0 } u
        ? new Microsoft.UI.Xaml.Media.Imaging.BitmapImage(new System.Uri(u)) : null;

    public Visibility ContextVisibility => HasContext ? Visibility.Visible : Visibility.Collapsed;
    // The reply marker is hidden for a grouped member (its parent is shown
    // directly above), mirroring the macOS web-style thread block.
    public Visibility ReplyVisibility => IsReply && !ConnectsToPrevious ? Visibility.Visible : Visibility.Collapsed;
    public Visibility ImagesVisibility => HasImages ? Visibility.Visible : Visibility.Collapsed;

    // -- Web-style thread grouping (see FeedThreading via FeedArrangeAsync) --
    private bool _connectsToPrevious;
    public bool ConnectsToPrevious
    {
        get => _connectsToPrevious;
        private set { if (SetProperty(ref _connectsToPrevious, value)) OnPropertyChanged(nameof(ReplyVisibility)); }
    }

    private bool _connectsToNext;
    public bool ConnectsToNext
    {
        get => _connectsToNext;
        private set
        {
            if (SetProperty(ref _connectsToNext, value))
            {
                OnPropertyChanged(nameof(ConnectorBottomVisibility));
                OnPropertyChanged(nameof(RowBorderThickness));
            }
        }
    }

    /// Connector line dropping from this avatar to the grouped reply below it.
    public Visibility ConnectorBottomVisibility => ConnectsToNext ? Visibility.Visible : Visibility.Collapsed;
    /// Drop the row's bottom divider inside a thread block so grouped posts read as one unit.
    public Thickness RowBorderThickness => new(0, 0, 0, ConnectsToNext ? 0 : 1);

    public void SetThreadConnectors(bool connectsToPrevious, bool connectsToNext)
    {
        ConnectsToPrevious = connectsToPrevious;
        ConnectsToNext = connectsToNext;
    }

    // Action-bar glyphs/brushes (Segoe MDL2): like heart, repost two-arrows.
    public string LikeGlyph => IsLiked ? "\uEB52" : "\uEB51";
    public Brush LikeBrush => Brush(IsLiked ? "AppLikeBrush" : "AppTertiaryTextBrush");
    public Brush RepostBrush => Brush(IsReposted ? "AppRepostBrush" : "AppTertiaryTextBrush");

    // Label for the repost menu's first item: cancel when already reposted, otherwise repost.
    public string RepostActionText => IsReposted ? "リポストを取り消す" : "リポスト";
    public string LikeActionText => IsLiked ? "いいねを取り消す" : "いいね";

    private static Brush Brush(string key) => (Brush)Application.Current.Resources[key];

    public int RepostCount => Actions.Repost.Count;
    public int LikeCount => Actions.Like.Count;
    public bool IsLiked => Actions.Like.IsOn;
    public bool IsReposted => Actions.Repost.IsOn;
    public bool IsSendingRepost => Actions.Repost.IsSending;

    public PostItem(PostDisplayDto dto, IAccountClient account, long readAt)
    {
        Account = account;
        Id = dto.Id;
        RowKey = dto.RowKey;
        AuthorDid = string.IsNullOrEmpty(dto.AuthorDid) ? Services.AtUri.Repo(Id) : dto.AuthorDid;
        Cid = dto.Cid;
        AuthorDisplayName = dto.AuthorDisplayName;
        AuthorHandle = dto.AuthorHandle;
        AvatarUrl = dto.AvatarUrl;
        Body = dto.Body;
        CopyText = dto.CopyText;
        Segments = dto.Segments;
        CreatedAt = dto.CreatedAt;
        ContextLabel = dto.ContextLabel;
        MediaWarning = dto.MediaWarning;
        Images = dto.Images;
        LinkCard = dto.LinkCard;
        Video = dto.Video;
        Quote = dto.Quote;
        ReplyParent = dto.ReplyParent;
        ReplyTarget = dto.ReplyTarget;
        ReplyCount = dto.ReplyCount;
        WebLinks = dto.WebLinks;
        Actions = Interactions.For(account.Did, Id, dto.LikeCount, dto.ViewerLikeUri, dto.RepostCount, dto.ViewerRepostUri, readAt);
    }

    public Task ToggleLikeAsync() => Actions.Like.SetAsync(!IsLiked,
        async () => (await Account.LikeAsync(Id, Cid)).RecordUri, Account.UnlikeAsync);

    public Task SetRepostAsync(bool on) => Actions.Repost.SetAsync(on,
        async () => (await Account.RepostAsync(Id, Cid)).RecordUri, Account.UnrepostAsync);
}
