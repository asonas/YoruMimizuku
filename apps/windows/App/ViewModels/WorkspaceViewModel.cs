using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;
using YoruMimizuku.App.Services;

namespace YoruMimizuku.App.ViewModels;

/// <summary><see cref="Search"/> is the transient search box result: it is never in
/// <see cref="WorkspaceViewModel.Tabs"/>, so selecting any sidebar row discards it.</summary>
public enum WorkspaceTabKind { Home, Notifications, SavedFeed, Filter, Search }

public sealed class WorkspaceTab : ObservableObject
{
    public WorkspaceTabKind Kind { get; }
    public string Id { get; }
    public string Title { get; }
    public string? Subtitle { get; }
    public SavedFilterModel? Filter { get; }
    /// <summary>The pinned feed or list a SavedFeed tab shows.</summary>
    public SavedFeedDto? SavedFeed { get; }

    public WorkspaceTab(WorkspaceTabKind kind, string id, string title, string? subtitle = null,
        SavedFilterModel? filter = null, SavedFeedDto? savedFeed = null)
    {
        Kind = kind; Id = id; Title = title; Subtitle = subtitle; Filter = filter; SavedFeed = savedFeed;
    }
}

/// <summary>The page the detail pane shows; the window builds its view.</summary>
public abstract class DetailPage
{
    /// <summary>The detail bar's title.</summary>
    public abstract string Title { get; }
}

/// <summary>A conversation; <paramref name="title"/> is its anchor's author.</summary>
public sealed class ConversationPage(string anchorUri, string title) : DetailPage
{
    public string AnchorUri { get; } = anchorUri;
    public override string Title => title;

    private bool _revealsMedia;

    /// <summary>Whether the reader uncovered the anchor's labeled media, with the
    /// conversation's 表示する / 隠す button or the timeline's s key.</summary>
    public bool RevealsMedia
    {
        get => _revealsMedia;
        set
        {
            if (_revealsMedia == value) return;
            _revealsMedia = value;
            RevealsMediaChanged?.Invoke();
        }
    }

    public event Action? RevealsMediaChanged;
}

public sealed class AuthorPage(AuthorViewModel author) : DetailPage
{
    public AuthorViewModel Author { get; } = author;
    public override string Title => Author.HeaderName;
}

/// <summary>
/// The window's workspace: the sidebar's timelines (Home, Notifications, the account's
/// pinned feeds and lists, and saved filters, cycled with Ctrl+Shift+J/K) and the detail pane where conversations and
/// author pages open beside the selected timeline (ADR 0026). Mirrors the Swift
/// WorkspaceModel (filter CRUD, openHashtagFilter) and DetailPaneModel.
/// </summary>
public sealed class WorkspaceViewModel : ObservableObject
{
    public ObservableCollection<WorkspaceTab> Tabs { get; } = new();

    /// <summary>The detail pane: one page at a time.</summary>
    public Core.DetailPaneModel<DetailPage> Detail { get; } = new();

    /// <summary>The authors this window's account muted (この人をミュート); every
    /// timeline in the window leaves their posts out.</summary>
    public Core.MutedAuthors Muted { get; set; } = new();

    /// <summary>This window's account. Every account-scoped call made from this
    /// window goes through it, so another window's switch never redirects it.
    /// Set when the shell is entered; null while signed out.</summary>
    public IAccountClient? Account { get; set; }

    public string? AccountDid => Account?.Did;

    /// <summary>Raised when tabs or the selection change so the shell can rebuild
    /// the navigation pane and show the selected tab's content.</summary>
    public event Action? Changed;
    public event Action? FiltersChanged;
    public event Action<PostItem?, bool>? ComposeRequested;
    public event Action<PostItem>? DeleteRequested;
    public event Action<IReadOnlyList<PostImageDto>, int>? ImagesRequested;

    public void OpenImages(IReadOnlyList<PostImageDto> images, int index) => ImagesRequested?.Invoke(images, index);

    public void Compose(PostItem? target = null, bool quote = false)
    {
        if (Account is null || target is not null && target.Account.Did != Account.Did) return;
        ComposeRequested?.Invoke(target, quote);
    }

    public void Delete(PostItem post)
    {
        if (post.IsOwnPost && AccountDid == post.Account.Did) DeleteRequested?.Invoke(post);
    }

    private WorkspaceTab _selected;
    public WorkspaceTab Selected
    {
        get => _selected;
        set { if (SetProperty(ref _selected, value)) Changed?.Invoke(); }
    }

    public WorkspaceTab HomeTab { get; }
    public WorkspaceTab NotificationsTab { get; }

    /// <summary>The account's pinned feeds and lists (savedFeedsPrefV2), read-only here.</summary>
    private readonly Core.SavedFeedsModel<SavedFeedDto> _savedFeeds = new();

    /// <summary>Raised when the pinned feeds' rows change while the selection stays, so
    /// the shell rebuilds the sidebar without reloading the shown timeline.</summary>
    public event Action? SavedFeedsChanged;

    public WorkspaceViewModel()
    {
        HomeTab = new WorkspaceTab(WorkspaceTabKind.Home, "home", "フォロー中");
        NotificationsTab = new WorkspaceTab(WorkspaceTabKind.Notifications, "notifications", "通知");
        Tabs.Add(HomeTab);
        Tabs.Add(NotificationsTab);
        _selected = HomeTab;
        _savedFeeds.Changed += ApplySavedFeeds;
    }

    /// <summary>Re-read the window account's pins. A failure keeps the rows shown.</summary>
    public async Task ReloadSavedFeedsAsync()
    {
        if (Account is not { } account) return;
        await _savedFeeds.LoadAsync(async () =>
        {
            try
            {
                return await account.PinnedFeedsLoadAsync();
            }
            catch (Exception ex)
            {
                AppLog.Write("pinned feeds load failed", ex);
                throw;
            }
        });
    }

    /// <summary>Drop the pins, and any load still running, when the window's account changes.</summary>
    public void ClearSavedFeeds() => _savedFeeds.Clear();

    /// <summary>
    /// Put the pins after 通知 — feeds, then lists, each in pin order, as in the macOS
    /// sidebar — reusing the tab of a pin that did not change. A selected pin that is no
    /// longer pinned falls back to home, which also stops its timeline polling.
    /// </summary>
    private void ApplySavedFeeds()
    {
        var existing = Tabs.Where(t => t.Kind == WorkspaceTabKind.SavedFeed).ToList();
        var pins = _savedFeeds.Sources
            .OrderBy(s => s.Kind)
            .Select(s => existing.FirstOrDefault(t => t.SavedFeed == s)
                ?? new WorkspaceTab(WorkspaceTabKind.SavedFeed, s.Id, s.Title, s.Description, savedFeed: s))
            .ToList();
        foreach (var tab in existing) Tabs.Remove(tab);
        var index = Tabs.IndexOf(NotificationsTab) + 1;
        foreach (var tab in pins) Tabs.Insert(index++, tab);
        if (Selected.Kind == WorkspaceTabKind.SavedFeed && !pins.Contains(Selected))
        {
            // A pin renamed elsewhere stays selected under its new row.
            Selected = pins.FirstOrDefault(t => t.Id == Selected.Id) ?? HomeTab;
            return;
        }
        SavedFeedsChanged?.Invoke();
    }

    public IReadOnlyList<SavedFilterModel> Filters => Tabs
        .Where(t => t.Kind == WorkspaceTabKind.Filter && t.Filter is not null)
        .Select(t => t.Filter!)
        .ToList();

    public void LoadFilters(IEnumerable<SavedFilterModel> filters)
    {
        foreach (var tab in Tabs.Where(t => t.Kind == WorkspaceTabKind.Filter).ToList())
        {
            Tabs.Remove(tab);
        }
        foreach (var filter in filters)
        {
            Tabs.Add(FilterTab(filter));
        }
        if (Selected.Kind is WorkspaceTabKind.Filter or WorkspaceTabKind.Search)
        {
            Selected = HomeTab;
        }
        Changed?.Invoke();
    }

    public void AddFilter(SavedFilterModel filter)
    {
        var tab = FilterTab(filter);
        Tabs.Add(tab);
        FiltersChanged?.Invoke();
        Selected = tab;
    }

    public void UpdateFilter(SavedFilterModel filter)
    {
        var existing = Tabs.FirstOrDefault(t => t.Kind == WorkspaceTabKind.Filter && t.Id == filter.Id.ToString());
        if (existing is null) return;
        var index = Tabs.IndexOf(existing);
        var replacement = FilterTab(filter);
        Tabs[index] = replacement;
        if (Selected == existing) Selected = replacement;
        FiltersChanged?.Invoke();
        Changed?.Invoke();
    }

    /// <summary>
    /// Add a <c>from:</c> condition for <paramref name="handle"/> to a filter (a person
    /// dropped on it) and save it. Null when the filter does not exist.
    /// </summary>
    public Core.AuthorDropResult? AddAuthor(string handle, string filterId)
    {
        if (Tabs.FirstOrDefault(t => t.Kind == WorkspaceTabKind.Filter && t.Id == filterId)?.Filter is not { } filter) return null;
        var (result, edited) = filter.ToCore().AddingAuthor(handle);
        if (result == Core.AuthorDropResult.Added) UpdateFilter(SavedFilterModel.From(edited));
        return result;
    }

    public void RemoveFilter(string id)
    {
        var tab = Tabs.FirstOrDefault(t => t.Kind == WorkspaceTabKind.Filter && t.Id == id);
        if (tab is null) return;
        var index = Tabs.IndexOf(tab);
        Tabs.Remove(tab);
        if (Selected == tab) Selected = Tabs[Math.Max(0, index - 1)];
        FiltersChanged?.Invoke();
        Changed?.Invoke();
    }

    /// <summary>Open the conversation around <paramref name="anchorUri"/> in the
    /// detail pane; <paramref name="title"/> is its author's name.</summary>
    public void OpenConversation(string anchorUri, string title)
    {
        Detail.Open(new Core.DetailEntry.Conversation(anchorUri), () => new ConversationPage(anchorUri, title));
    }

    /// <summary>Uncover or cover <paramref name="post"/>'s labeled media in the detail
    /// pane, opening its conversation first when another page is shown (the s key).
    /// Port of the Swift <c>DetailPaneModel.toggleMediaReveal</c>.</summary>
    public void ToggleMediaReveal(PostItem post)
    {
        OpenConversation(post.Id, post.AuthorDisplayName);
        if (Detail.Current is ConversationPage page) page.RevealsMedia = !page.RevealsMedia;
    }

    /// <summary>Open <paramref name="post"/>'s conversation on its レコード tab (レコードを表示).</summary>
    public void OpenRecord(PostItem post)
    {
        Detail.OpenRecord(new Core.DetailEntry.Conversation(post.Id), () => new ConversationPage(post.Id, post.AuthorDisplayName));
    }

    public void OpenAuthor(PostItem post)
    {
        var actor = post.AuthorDid;
        if (actor is null) return;
        OpenAuthor(actor, post.AuthorHandle, post.AuthorDisplayName, post.AvatarUrl);
    }

    /// <summary>Open a user's page in the detail pane. The tapped avatar's basics
    /// seed the header while the full profile loads.</summary>
    public void OpenAuthor(string actor, string handle, string displayName, string? avatarUrl)
    {
        Detail.Open(new Core.DetailEntry.Author(actor),
            () => new AuthorPage(new AuthorViewModel(actor, handle, displayName, avatarUrl)));
    }

    /// <summary>Create-or-select a hashtag filter tab (used when tapping a #tag in a post).</summary>
    public void OpenHashtagFilter(string tag)
    {
        var clean = tag.TrimStart('#').Trim();
        if (clean.Length == 0) return;
        var existing = Tabs.FirstOrDefault(t =>
            t.Kind == WorkspaceTabKind.Filter &&
            t.Filter is { } f && f.Terms.Count == 1 &&
            f.Terms[0].Kind == FilterTermKind.Hashtag &&
            string.Equals(f.Terms[0].Value.TrimStart('#'), clean, StringComparison.OrdinalIgnoreCase));
        if (existing is not null) { Selected = existing; return; }
        var filter = new SavedFilterModel
        {
            Name = "#" + clean,
            Terms = { new FilterTermModel { Kind = FilterTermKind.Hashtag, Value = clean } }
        };
        AddFilter(filter);
    }

    public void BeginSearch()
    {
        if (Selected.Kind != WorkspaceTabKind.Search)
            Selected = new WorkspaceTab(WorkspaceTabKind.Search, "search", "検索");
    }

    /// <summary>Show posts matching <paramref name="text"/> in the timeline column without
    /// adding a filter. Blank text is a no-op. Mirrors the Swift openSearch(query:).</summary>
    public void OpenSearch(string text)
    {
        if (Core.SavedFilter.ForSearch(text) is not { } filter) return;
        var model = SavedFilterModel.From(filter);
        Selected = new WorkspaceTab(WorkspaceTabKind.Search, "search", "検索: " + model.Name, filter: model);
    }

    /// <summary>Keep the shown search as a filter in the sidebar and select it.</summary>
    public void SaveSearchAsFilter()
    {
        if (Selected is { Kind: WorkspaceTabKind.Search, Filter: { } filter }) AddFilter(filter);
    }

    private static WorkspaceTab FilterTab(SavedFilterModel filter) =>
        new(WorkspaceTabKind.Filter, filter.Id.ToString(), filter.DisplayName, filter.Summary, filter: filter);

    public void SelectNextTab() => Cycle(1);
    public void SelectPreviousTab() => Cycle(-1);

    private void Cycle(int delta)
    {
        if (Tabs.Count == 0) return;
        var index = Tabs.IndexOf(Selected);
        var next = ((index + delta) % Tabs.Count + Tabs.Count) % Tabs.Count;
        Selected = Tabs[next];
    }
}
