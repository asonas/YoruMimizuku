using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Media;
using Windows.System;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Services;
using YoruMimizuku.App.ViewModels;
using YoruMimizuku.App.Views;
using CoreVirtualKeyStates = Windows.UI.Core.CoreVirtualKeyStates;

namespace YoruMimizuku.App;

public sealed partial class MainWindow : Window
{
    private readonly Microsoft.UI.System.ThemeSettings _themeSettings;
    private readonly WorkspaceViewModel _workspace = new();
    private NotificationsViewModel? _notifications;
    private readonly Dictionary<string, NotificationsViewModel> _notificationsByAccount = [];
    private readonly Dictionary<string, Core.MutedAuthors> _mutedByAccount = [];
    private readonly Dictionary<(string Did, WorkspaceTabKind Kind, string Id, string? Query), TimelineViewModel> _timelines = [];
    private readonly DispatcherTimer _notificationsTimer = new() { Interval = TimeSpan.FromSeconds(30) };
    private SavedFilterStore? _filterStore;
    // Last unread count we already alerted on, so a steady or falling count does
    // not re-toast. Starts at 0; the first load anchors unread to 0 (see
    // NotificationsViewModel), so only genuinely new activity raises it.
    private int _lastNotifiedUnread;
    // Only the primary window owns the app-wide singletons: the updater, notification polling, and OS toasts. Secondary windows (Ctrl+Shift+N)
    // are independent workspaces over the same session, mirroring macOS WindowGroup.
    private readonly bool _isPrimary;
    private static readonly System.Collections.Generic.List<MainWindow> OpenWindows = new();
    // Cached token-free account list for the footer switcher menu, refreshed when
    // the shell is entered / switched so the menu builds synchronously on open.
    private System.Collections.Generic.List<AccountSummaryDto> _accountSummaries = new();
    // The account this window's shell shows, and the same account while its session has
    // expired and waits to sign in again (ADR 0018). Entering the shell clears _reauth.
    private AccountDto? _account;
    private AccountDto? _reauth;
    private static MainWindow? _activeWindow;

    public MainWindow() : this(true) { }

    public MainWindow(bool isPrimary)
    {
        _isPrimary = isPrimary;
        OpenWindows.Add(this);
        InitializeComponent();
        Title = "YoruMimizuku";
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(DragRegion);
        RootGrid.Loaded += (_, _) => RootGrid.XamlRoot.Changed += (_, _) => UpdateLayout();
        AccountBar.Height = Core.DesignMetrics.AccountBarHeight;
        Scenery.Height = Core.DesignMetrics.SceneryHeight;
        _themeSettings = Microsoft.UI.System.ThemeSettings.CreateForWindowId(AppWindow.Id);
        RootGrid.ActualThemeChanged += (_, _) => UpdateColors();
        AppSettings.Shared.AppearanceChanged += ApplyAppearance;
        _themeSettings.Changed += OnContrastChanged;
        ApplyAppearance();
        _activeWindow = this;
        Activated += (_, args) =>
        {
            _activeWindow = this;
            // Pins are managed on the server, so re-read them whenever the window comes
            // forward, as macOS does when the app becomes active.
            if (args.WindowActivationState != WindowActivationState.Deactivated) _ = _workspace.ReloadSavedFeedsAsync();
        };
        AppIcon.TrySetWindowIcon(this);
        if (isPrimary) NotificationAlerts.Shared.Register();
        AppWindow.Closing += OnWindowClosing;
        Closed += (_, args) =>
        {
            // A programmatic Close() can bypass AppWindow.Closing.
            if (Editor is not null)
            {
                args.Handled = true;
                ScheduleWindowClose();
                return;
            }
            OpenWindows.Remove(this);
            if (_activeWindow == this) _activeWindow = null;
            _notificationsTimer.Stop();
            AppSettings.Shared.AppearanceChanged -= ApplyAppearance;
            _themeSettings.Changed -= OnContrastChanged;
            AppSettings.Shared.NotificationSettingsChanged -= OnNotificationSettingsChanged;
            App.Client.SessionExpired -= OnSessionExpired;
            if (!_isPrimary) return;
            // Persist where the user left the primary window so it relaunches at the
            // same place/size (including the maximized state).
            SaveWindowPlacement();
            UpdateService.Shared.Shutdown();
            NotificationAlerts.Shared.Unregister();
        };
        WindowPlacement.SetMinimumSize(this, 500, 540);
        _workspace.Changed += OnWorkspaceChanged;
        _workspace.FiltersChanged += SaveFilters;
        _workspace.ComposeRequested += OnComposeRequested;
        _workspace.DeleteRequested += OnDeleteRequested;
        _workspace.ImagesRequested += OpenImages;
        _workspace.SavedFeedsChanged += BuildTabs;
        _workspace.Detail.Changed += ShowDetail;
        _notificationsTimer.Interval = TimeSpan.FromSeconds(AppSettings.Shared.NotificationPollIntervalSeconds);
        _notificationsTimer.Tick += async (_, _) =>
        {
            if (_notifications is { } notifications) await notifications.LoadAsync();
        };
        AppSettings.Shared.NotificationSettingsChanged += OnNotificationSettingsChanged;
        App.Client.SessionExpired += OnSessionExpired;
        // Layout changes can move focus to the search field. They must not replace
        // the timeline, so only a click, typing or Ctrl+F starts a search.
        SearchBox.AddHandler(UIElement.PointerPressedEvent, new PointerEventHandler((_, _) => BeginSearch()), true);
        SearchBox.TextChanged += (_, args) =>
        {
            if (args.Reason == AutoSuggestionBoxTextChangeReason.UserInput) BeginSearch();
        };
        RootGrid.PreviewKeyDown += OnWindowShortcut;
        RootGrid.KeyDown += OnRootKeyDown;
        _ = InitializeAsync();
    }

    private bool _compact;
    private bool? _manualCompact;
    private bool _overlay;
    private double _timelineFraction = Core.DesignMetrics.TimelineWidth /
        (Core.DesignMetrics.TimelineWidth + Core.DesignMetrics.DetailWidth);
    private UIElement? _returnFocus;

    private void ApplyAppearance()
    {
        RootGrid.RequestedTheme = AppSettings.Shared.Appearance switch
        {
            Core.AppearanceMode.Light => ElementTheme.Light,
            Core.AppearanceMode.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
        UpdateColors();
    }

    private void OnContrastChanged(Microsoft.UI.System.ThemeSettings sender, object args) =>
        DispatcherQueue.TryEnqueue(UpdateColors);

    private void UpdateColors()
    {
        bool dark = RootGrid.ActualTheme == ElementTheme.Dark;
        ThemeService.Shared.UpdateBrushes(dark, _themeSettings.HighContrast);
        var titleBar = AppWindow.TitleBar;
        titleBar.ButtonBackgroundColor = titleBar.ButtonInactiveBackgroundColor = Colors.Transparent;
        titleBar.ButtonForegroundColor = ((SolidColorBrush)Application.Current.Resources["AppTextBrush"]).Color;
        titleBar.ButtonInactiveForegroundColor = ((SolidColorBrush)Application.Current.Resources["AppSecondaryTextBrush"]).Color;
        UpdateScenery();
    }

    private void OnLibrarySizeChanged(object sender, SizeChangedEventArgs e) => UpdateScenery();

    private void UpdateScenery()
    {
        var visible = Core.SidebarScenery.IsVisible(
            AppSettings.Shared.ShowsSidebarScenery && !_compact && !_themeSettings.HighContrast,
            Library.ActualHeight, LibraryItems.ActualHeight);
        Scenery.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
        if (!visible) return;
        var file = RootGrid.ActualTheme == ElementTheme.Dark ? "ridge-dark.svg" : "ridge-light.svg";
        var uri = new Uri($"ms-appx:///scenery/{file}");
        if (Scenery.Source is not SvgImageSource source || source.UriSource != uri)
            Scenery.Source = new SvgImageSource(uri);
    }

    private void OnToggleSidebar(object sender, RoutedEventArgs e)
    {
        _manualCompact = !_compact;
        UpdateLayout();
    }

    private void OnShellSizeChanged(object sender, SizeChangedEventArgs e) => UpdateLayout();

    private void OnDividerDrag(object sender, DragDeltaEventArgs e)
    {
        _timelineFraction = (TimelineColumn.ActualWidth + e.HorizontalChange) / Panes.ActualWidth;
        UpdateLayout();
        _timelineFraction = TimelineColumn.Width.Value / Panes.ActualWidth;
    }

    private void UpdateLayout()
    {
        const double minTimeline = 360, minDetail = 320;
        double width = ShellRoot.ActualWidth;
        if (width <= 0) return;
        SidebarToggle.IsEnabled = width >= Core.DesignMetrics.SidebarWidth + minTimeline;
        bool compact = !SidebarToggle.IsEnabled ||
            (_manualCompact ?? width < Core.DesignMetrics.SidebarWidth + minTimeline + minDetail);
        if (compact != _compact)
        {
            _compact = compact;
            DraftsLabel.Visibility = AccountLabels.Visibility =
                FeedLabel.Visibility = ListLabel.Visibility = FilterLabel.Visibility =
                compact ? Visibility.Collapsed : Visibility.Visible;
            AccountBar.Padding = new Thickness(compact ? 4 : 14, 0, compact ? 4 : 14, 0);
            OwnProfile.HorizontalAlignment = compact ? HorizontalAlignment.Center : HorizontalAlignment.Left;
            OwnProfile.Margin = compact ? new Thickness(0, 0, 0, 32) : new Thickness(0);
            AccountFooter.Margin = compact ? new Thickness(0, 0, 32, 0) : new Thickness(46, 0, 32, 0);
            AccountFooter.VerticalAlignment = compact ? VerticalAlignment.Bottom : VerticalAlignment.Center;
            AccountFooter.Height = compact ? 28 : 48;
            SettingsButton.VerticalAlignment = compact ? VerticalAlignment.Bottom : VerticalAlignment.Center;
            BuildTabs();
            UpdateScenery();
        }
        double sidebar = compact ? 72 : Core.DesignMetrics.SidebarWidth;
        SidebarColumn.Width = new GridLength(sidebar);
        double available = width - sidebar;
        _overlay = available < minTimeline + minDetail;
        TimelineColumn.Width = _overlay ? new GridLength(1, GridUnitType.Star)
            : new GridLength(Math.Clamp(available * _timelineFraction, minTimeline, Math.Min(960, available - minDetail)));
        DetailColumn.Width = _overlay ? new GridLength(0) : new GridLength(1, GridUnitType.Star);
        Grid.SetColumn(DetailPane, _overlay ? 0 : 1);

        // Caption insets are in physical pixels. Keep a drag target between search and detail.
        double inset = AppWindow.TitleBar.RightInset / (RootGrid.XamlRoot?.RasterizationScale ?? 1);
        CaptionInset.Width = new GridLength(inset > 0 ? inset : 138);
        bool showHeader = _workspace.Detail.Current is not null && Panes.Visibility == Visibility.Visible;
        DetailBar.Visibility = showHeader ? Visibility.Visible : Visibility.Collapsed;
        double space = width - CaptionInset.Width.Value;
        SearchBox.Width = _overlay && showHeader ? Math.Clamp(space - 268, 70, 174) : 174;
        DetailBar.Width = Math.Max(0, _overlay
            ? space - SearchBox.Width - 80
            : space - sidebar - TimelineColumn.Width.Value);
        Divider.Visibility = _overlay ? Visibility.Collapsed : Visibility.Visible;
        bool hasPage = _workspace.Detail.Current is not null || Editor is not null;
        SizeEditor();
        DetailPane.Visibility = !_overlay || hasPage ? Visibility.Visible : Visibility.Collapsed;
        ContentHost.Visibility = _overlay && hasPage ? Visibility.Collapsed : Visibility.Visible;
    }

    private async Task InitializeAsync()
    {
        try
        {
            // Restore the persisted session (DPAPI): skip the login screen if an
            // account is already stored.
            var account = await App.Client.CurrentAccountAsync();
            if (account is not null)
            {
                EnterShell(account);
            }
            else
            {
                ShowLogin();
            }
        }
        catch (Exception ex)
        {
            AppLog.Write("startup failed", ex);
            ShowFatal($"起動に失敗しました。\n{ex.Message}\n\nログ: {AppLog.Path}");
        }
    }

    /// Show the login view over the shell. With <paramref name="reauth"/> it signs in again to
    /// that expired account: pre-filled with its handle, and キャンセル returns to the shell,
    /// which stays loaded behind it.
    private void ShowLogin(AccountDto? reauth = null)
    {
        if (Lightbox.Visibility == Visibility.Visible) CloseLightbox();
        var login = new LoginView(reauth?.Handle ?? reauth?.Did, canCancel: reauth is not null);
        login.Authenticated += did =>
        {
            if (ReferenceEquals(LoginHost.Content, login)) OnAuthenticated(did, reauth);
        };
        login.Cancelled += () =>
        {
            LoginHost.Content = null;
            LoginHost.Visibility = Visibility.Collapsed;
            ShellRoot.Visibility = Visibility.Visible;
            UpdateLayout();
        };
        LoginHost.Content = login;
        LoginHost.Visibility = Visibility.Visible;
        ShellRoot.Visibility = Visibility.Collapsed;
        DetailBar.Visibility = Visibility.Collapsed;
    }

    /// A call made as some account found its refresh token dead. If it is this window's
    /// account and no sign-in again is pending, keep the account and ask the user to sign
    /// in to it again (ADR 0018 §5.1). Raised on any thread.
    private void OnSessionExpired(string did) => DispatcherQueue.TryEnqueue(() =>
    {
        if (_account is not { } account || account.Did != did || _reauth is not null) return;
        AppLog.Write($"Session expired; prompting re-auth for {did}");
        _reauth = account;
        ReauthBar.IsOpen = true;
        ShowLogin(account);
    });

    private void OnReauthClick(object sender, RoutedEventArgs e)
    {
        if (_reauth is { } account) ShowLogin(account);
    }

    /// Restore the persisted window placement (position, size, maximized state)
    /// via Win32 SetWindowPlacement. Called once at launch before Activate so the
    /// window appears at its remembered geometry instead of the WinUI default.
    public void RestoreSavedWindowPlacement()
    {
        WindowPlacement.Apply(this, AppSettings.Shared.WindowPlacement);
    }

    private void SaveWindowPlacement()
    {
        if (WindowPlacement.Capture(this) is { } placement)
        {
            AppSettings.Shared.WindowPlacement = placement;
        }
    }

    private async void OnAuthenticated(string did, AccountDto? expected)
    {
        try
        {
            if (Editor is not null && expected is not null && did != expected.Did)
            {
                await App.Client.SwitchAccountAsync(expected.Did);
                ShowLogin(expected);
                ToastCenter.Shared.Show(RootGrid.XamlRoot, "元のアカウントで再ログインしてください");
                return;
            }
            var summaries = await App.Client.AccountSummariesAsync();
            var signedIn = summaries.Single(a => a.Did == did);
            LoginHost.Content = null;
            EnterShell(new AccountDto(did, signedIn.Handle));
        }
        catch (Exception ex)
        {
            AppLog.Write("sign-in failed", ex);
            ShowLogin(expected);
        }
    }

    /// Build the shell for <paramref name="account"/>. Signing in again lands here too, so a
    /// fresh client and freshly loaded tabs replace the expired ones.
    private void EnterShell(AccountDto? account)
    {
        if (account is null) { ShowLogin(); return; }
        if (Lightbox.Visibility == Visibility.Visible) CloseLightbox();
        HideSettings();
        _account = account;
        _reauth = null;
        ReauthBar.IsOpen = false;
        // Detail pages were built on the previous client, so they go with it.
        _workspace.Detail.Close();
        var client = App.Client.ForAccount(account.Did);
        _workspace.Account = client;
        Editor?.Vm.Resume(client);
        if (!_mutedByAccount.TryGetValue(account.Did, out var muted))
            _mutedByAccount[account.Did] = muted = new();
        _workspace.Muted = muted;
        if (!_notificationsByAccount.TryGetValue(account.Did, out var notifications))
        {
            _notificationsByAccount[account.Did] = notifications = new(client);
            notifications.PropertyChanged += (_, e) =>
            {
                if (notifications != _notifications || e.PropertyName != nameof(NotificationsViewModel.UnreadCount)) return;
                BuildTabs();
                var unread = notifications.UnreadCount;
                if (_isPrimary && unread > _lastNotifiedUnread) NotificationAlerts.Shared.NotifyNewActivity(unread, this);
                _lastNotifiedUnread = unread;
            };
        }
        _notifications = notifications;
        _lastNotifiedUnread = notifications.UnreadCount;
        AccountAvatar.ProfilePicture = null;
        SearchBox.Text = "";
        // Pins belong to the account, so the previous account's go, and the new one's load.
        _workspace.ClearSavedFeeds();
        _ = _workspace.ReloadSavedFeedsAsync();
        _filterStore = new SavedFilterStore(account.Did);
        _workspace.LoadFilters(_filterStore?.Load() ?? Array.Empty<SavedFilterModel>());
        LoginHost.Visibility = Visibility.Collapsed;
        ShellRoot.Visibility = Visibility.Visible;
        DraftsCount.Text = "";
        ToolTipService.SetToolTip(DraftsButton, "下書き");
        AutomationProperties.SetName(DraftsButton, "下書き");
        DraftsButton.Visibility = Visibility.Visible;
        _ = LoadDraftsAsync(account.Did);
        BuildTabs();
        _ = LoadAccountFooterAsync(account);
        if (_isPrimary) _notificationsTimer.Start();
    }

    /// React to a live notification-settings change: re-apply the poll interval
    /// (primary window owns the timer) and rebuild tabs so the badge respects the
    /// show/hide preference.
    private void OnNotificationSettingsChanged()
    {
        if (_isPrimary)
        {
            var wasRunning = _notificationsTimer.IsEnabled;
            _notificationsTimer.Stop();
            _notificationsTimer.Interval = TimeSpan.FromSeconds(AppSettings.Shared.NotificationPollIntervalSeconds);
            if (wasRunning) _notificationsTimer.Start();
        }
        BuildTabs();
    }

    private async Task LoadAccountFooterAsync(AccountDto account)
    {
        if (_workspace.Account is not { } client) return;
        ShowAccount(account, null);
        try
        {
            var summaries = await App.Client.AccountSummariesAsync();
            if (_workspace.Account != client) return;
            _accountSummaries = summaries;
        }
        catch (Exception ex) { AppLog.Write("account summaries load failed", ex); }
        try
        {
            var profile = await client.ProfileAsync(account.Did);
            if (_workspace.Account == client && profile.Did == account.Did) ShowAccount(account, profile);
        }
        catch (Exception ex) { AppLog.Write("account profile load failed", ex); }
    }

    private void ShowAccount(AccountDto account, ProfileDto? profile)
    {
        var handle = profile?.Handle ?? account.Handle;
        AccountHandle.Text = string.IsNullOrWhiteSpace(handle) ? account.Did : "@" + handle;
        AccountName.Text = profile?.DisplayName?.Trim() ?? "";
        AccountName.Visibility = AccountName.Text.Length > 0 && AccountName.Text != handle &&
            AccountName.Text != AccountHandle.Text ? Visibility.Visible : Visibility.Collapsed;
        AccountAvatar.DisplayName = AccountName.Text.Length > 0 ? AccountName.Text : AccountHandle.Text;
        AccountAvatar.ProfilePicture = Uri.TryCreate(profile?.AvatarUrl, UriKind.Absolute, out var url)
            ? new BitmapImage(url) : null;
        AutomationProperties.SetName(AccountFooter, $"アカウントを切り替える {AccountHandle.Text}");
        AccountFooter.Visibility = Visibility.Visible;
    }

    private void OnOwnProfile(object sender, RoutedEventArgs e)
    {
        if (_workspace.AccountDid is not { } did) return;
        HideSettings();
        _workspace.OpenAuthor(did, AccountHandle.Text.TrimStart('@'), AccountName.Text,
            (AccountAvatar.ProfilePicture as BitmapImage)?.UriSource?.OriginalString);
    }

    // -- Account switcher (footer menu) --

    /// Build the footer account menu from the cached summaries: each stored account
    /// (active one checked), then "アカウントを追加…" and "ログアウト". Mirrors the
    /// macOS sidebar account switcher.
    private void OnAccountMenuOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu) return;
        menu.Items.Clear();
        foreach (var summary in _accountSummaries)
        {
            var item = new MenuFlyoutItem
            {
                Text = summary.Handle is { Length: > 0 } h ? "@" + h : summary.Did,
                Tag = summary.Did
            };
            if (summary.Did == _workspace.AccountDid)
            {
                item.Icon = new FontIcon { Glyph = "" }; // checkmark on the active account
            }
            item.Click += OnSwitchAccountClick;
            menu.Items.Add(item);
        }
        if (_accountSummaries.Count > 0) menu.Items.Add(new MenuFlyoutSeparator());
        var add = new MenuFlyoutItem { Text = "アカウントを追加…" };
        add.Click += OnAddAccountClick;
        menu.Items.Add(add);
        var logout = new MenuFlyoutItem { Text = "ログアウト" };
        logout.Click += OnLogOutClick;
        menu.Items.Add(logout);
    }

    private async void OnSwitchAccountClick(object sender, RoutedEventArgs e)
    {
        if (sender is MenuFlyoutItem { Tag: string did } && did != _workspace.AccountDid)
        {
            await SwitchToAccountAsync(did);
        }
    }

    private async void OnAddAccountClick(object sender, RoutedEventArgs e)
    {
        // Show the login view while keeping the current account stored; a successful
        // login adds the new account, makes it current, and re-enters the shell via
        // OnAuthenticated. Cancelling leaves the current account intact on relaunch.
        if (!_changingAccount && await CloseComposerAsync()) ShowLogin();
    }

    private async void OnLogOutClick(object sender, RoutedEventArgs e) => await LogOutAndAdvanceAsync();

    /// Switch the active account and rebuild the shell for it.
    private async Task SwitchToAccountAsync(string did)
    {
        if (_changingAccount) return;
        _changingAccount = true;
        try
        {
            if (!await CloseComposerAsync()) return;
            await App.Client.SwitchAccountAsync(did);
            var summaries = await App.Client.AccountSummariesAsync();
            var account = summaries.Single(a => a.Did == did);
            EnterShell(new AccountDto(did, account.Handle));
        }
        catch (Exception ex) { AppLog.Write("switch account failed", ex); }
        finally { _changingAccount = false; }
    }

    /// Log out the current account and advance to the next stored one (re-entering
    /// the shell for it), or fall back to the login screen when none remain. The
    /// menu's ログアウト (mirrors macOS AccountManager.removeAndAdvance).
    private async Task LogOutAndAdvanceAsync()
    {
        if (_workspace.AccountDid is not { } did) return;
        var affected = OpenWindows.Where(w => w._workspace.AccountDid == did).ToList();
        if (affected.Any(w => w._changingAccount)) return;
        foreach (var window in affected) window._changingAccount = true;
        try
        {
            foreach (var window in affected)
            {
                if (await window.CloseComposerAsync()) continue;
                window.Activate();
                return;
            }
            var next = await App.Client.RemoveAndAdvanceAsync(did);
            var account = next.NextDid is null ? null : await App.Client.CurrentAccountAsync();
            foreach (var window in OpenWindows)
            {
                window._notificationsByAccount.Remove(did);
                window._mutedByAccount.Remove(did);
                foreach (var key in window._timelines.Keys.Where(k => k.Did == did).ToList())
                    window._timelines.Remove(key);
                if (window._workspace.AccountDid != did) continue;
                if (account is null) window.LeaveShell();
                else window.EnterShell(account);
            }
        }
        catch (Exception ex) { AppLog.Write("log out failed", ex); }
        finally { foreach (var window in affected) window._changingAccount = false; }
    }

    private void LeaveShell()
    {
        _notificationsTimer.Stop();
        _account = null;
        _notifications = null;
        ContentHost.Content = null;
        _reauth = null;
        ReauthBar.IsOpen = false;
        _workspace.Detail.Close();
        _workspace.Account = null;
        DraftsButton.Visibility = Visibility.Collapsed;
        _workspace.ClearSavedFeeds();
        _accountSummaries = new();
        AccountFooter.Visibility = Visibility.Collapsed;
        ShowLogin();
    }

    private WorkspaceTab? _lastTab;

    private void OnWorkspaceChanged()
    {
        HideSettings();
        if (_overlay)
        {
            _workspace.Detail.Close();
            if (_workspace.Selected != _lastTab && !_changingAccount && ShellRoot.Visibility == Visibility.Visible)
                _ = CloseComposerAsync();
        }
        _lastTab = _workspace.Selected;
        // Keep keyboard focus on the existing row when only the selection changed.
        var rows = new[] { FixedItems, FeedRows, ListRows, FilterRows }
            .SelectMany(panel => panel.Children.OfType<RadioButton>()).ToList();
        if (rows.Select(row => row.Tag).SequenceEqual(_workspace.Tabs))
        {
            foreach (var row in rows)
                row.IsChecked = ReferenceEquals(row.Tag, _workspace.Selected);
        }
        else BuildTabs();
        _ = ShowSelectedAsync();
    }

    private void BuildTabs()
    {
        FixedItems.Children.Clear();
        FeedRows.Children.Clear();
        ListRows.Children.Clear();
        FilterRows.Children.Clear();
        // Measure with the same font as the shortcuts, including Windows text scaling.
        var sample = new TextBlock { Text = "Ctrl+M", FontSize = 13 };
        sample.Measure(new Windows.Foundation.Size(double.PositiveInfinity, double.PositiveInfinity));
        double shortcutWidth = Math.Ceiling(sample.DesiredSize.Width);
        for (int index = 0; index < _workspace.Tabs.Count; index++)
        {
            var tab = _workspace.Tabs[index];
            var rows = tab.Kind switch
            {
                WorkspaceTabKind.Filter => FilterRows,
                WorkspaceTabKind.SavedFeed when tab.SavedFeed?.Kind == Core.SavedFeedKind.List => ListRows,
                WorkspaceTabKind.SavedFeed => FeedRows,
                _ => FixedItems,
            };
            rows.Children.Add(MakeNavItem(tab, index, shortcutWidth));
        }
        Feeds.Visibility = FeedRows.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        Lists.Visibility = ListRows.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private RadioButton MakeNavItem(WorkspaceTab tab, int index, double shortcutWidth)
    {
        var item = new RadioButton
        {
            Style = (Style)RootGrid.Resources["SidebarRow"],
            GroupName = "Timelines",
            Tag = tab,
            IsChecked = ReferenceEquals(tab, _workspace.Selected),
        };
        item.Click += (_, _) => SelectRow(index);
        var row = new Grid();
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(44) });
        row.Children.Add(IconFor(tab));
        int unread = tab.Kind == WorkspaceTabKind.Notifications && AppSettings.Shared.ShowsUnreadBadges
            ? _notifications?.UnreadCount ?? 0 : 0;
        string hint = index < 9 ? $"Ctrl+{index + 1}" : "";
        AutomationProperties.SetName(item, unread > 0 ? $"{tab.Title}、未読 {unread}" : tab.Title);
        AutomationProperties.SetAcceleratorKey(item, hint);
        ToolTipService.SetToolTip(item, $"{tab.Title} {hint}".TrimEnd());
        if (!_compact)
        {
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(shortcutWidth + 17) });
            var title = new TextBlock
            {
                Text = tab.Title, TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center,
            };
            Grid.SetColumn(title, 1);
            row.Children.Add(title);
            var suffix = new TextBlock
            {
                Text = unread > 0 ? (unread > 99 ? "99+" : unread.ToString()) : hint,
                FontWeight = unread > 0 ? Microsoft.UI.Text.FontWeights.Bold : Microsoft.UI.Text.FontWeights.Normal,
                Foreground = (Brush)Application.Current.Resources[unread > 0 ? "AppRepostBrush" : "AppSecondaryTextBrush"],
                FontSize = 13, Margin = new Thickness(4, 0, 13, 0), VerticalAlignment = VerticalAlignment.Center,
            };
            suffix.HorizontalAlignment = unread > 0 ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            if (unread > 0) suffix.FontFamily = new FontFamily("Consolas");
            Grid.SetColumn(suffix, 2);
            row.Children.Add(suffix);
        }
        item.Content = row;
        if (tab.SavedFeed is { } pin)
        {
            // Pins are managed in Bluesky, so the row has no edit or close button. Its
            // tooltip carries what the macOS header's info popover shows.
            ToolTipService.SetToolTip(item, string.Join("\n", new[]
            {
                pin.Title,
                pin.Description,
                pin.CreatorHandle is { Length: > 0 } handle ? "@" + handle : null,
                pin.Id,
            }.Where(line => !string.IsNullOrWhiteSpace(line))));
            // Only the window account's own curated lists take people.
            if (pin.IsCuratedList && pin.CreatorDid == _workspace.AccountDid)
            {
                AcceptAuthorDrops(item, pin.Title, async author =>
                {
                    if (_workspace.Account is not { } account) return;
                    await ListMembershipMenu.AddDroppedAsync(item.XamlRoot, account.ListMembership, author, pin.Id, pin.Title);
                });
            }
            return item;
        }
        if (tab.Filter is not { } filter) return item;
        ToolTipService.SetToolTip(item, _compact ? $"{tab.Title}\n{filter.Summary}" : filter.Summary);
        var menu = new MenuFlyout();
        var edit = new MenuFlyoutItem { Text = "編集…" };
        edit.Click += async (_, _) => await OpenFilterEditorAsync(filter);
        var remove = new MenuFlyoutItem { Text = "削除" };
        remove.Click += (_, _) => _workspace.RemoveFilter(tab.Id);
        menu.Items.Add(edit);
        menu.Items.Add(remove);
        item.ContextFlyout = menu;
        AcceptAuthorDrops(item, tab.Title, author =>
        {
            // Adding rebuilds the sidebar, which detaches this row.
            var origin = item.XamlRoot;
            var message = _workspace.AddAuthor(author.Handle, tab.Id) switch
            {
                Core.AuthorDropResult.Added => $"@{author.Handle} を「{tab.Title}」に追加しました",
                Core.AuthorDropResult.AlreadyIncluded => $"@{author.Handle} はすでに「{tab.Title}」にいます",
                Core.AuthorDropResult.WouldMatchNothing => $"「{tab.Title}」は条件を AND でつなぐため、2 人目は追加できません",
                _ => null
            };
            if (message is not null) ToastCenter.Shared.Show(origin, message);
            return Task.CompletedTask;
        });
        return item;
    }

    /// <summary>
    /// A post's avatar dropped on the row adds its author to the list or filter; the row
    /// is outlined while a drag hovers over it (the macOS sidebar's AuthorDropTarget).
    /// </summary>
    private void AcceptAuthorDrops(RadioButton item, string title, Func<DraggedAuthor, Task> onDrop)
    {
        item.AllowDrop = true;
        void Outline(bool on)
        {
            item.BorderBrush = on ? (Brush)Application.Current.Resources["AppAccentBrush"] : null;
            item.BorderThickness = new Thickness(on ? 2 : 0);
        }
        item.DragOver += (_, e) =>
        {
            if (!DraggedAuthor.IsIn(e.DataView)) return;
            e.AcceptedOperation = Windows.ApplicationModel.DataTransfer.DataPackageOperation.Copy;
            e.DragUIOverride.Caption = $"「{title}」に追加";
            Outline(true);
        };
        item.DragLeave += (_, _) => Outline(false);
        item.Drop += async (_, e) =>
        {
            Outline(false);
            if (await DraggedAuthor.ReadAsync(e.DataView) is { } author) await onDrop(author);
        };
    }

    private static IconElement IconFor(WorkspaceTab tab) => new FontIcon
    {
        FontSize = 18,
        Glyph = tab.Kind switch
        {
            WorkspaceTabKind.Home => "\uE80F",            // Home
            WorkspaceTabKind.Notifications => "\uEA8F",   // Ringer
            WorkspaceTabKind.SavedFeed when tab.SavedFeed?.Kind == Core.SavedFeedKind.List => "\uE8FD", // BulletedList
            WorkspaceTabKind.SavedFeed => "\uE909",       // World: a feed from the network
            WorkspaceTabKind.Filter => "\uE71C",          // Filter
            _ => "\uE80F"
        }
    };

    private async void OnAddFilter(object sender, RoutedEventArgs e) => await OpenFilterEditorAsync(null);

    private async void OnDeleteRequested(PostItem post)
    {
        if (VisualTreeHelper.GetOpenPopupsForXamlRoot(RootGrid.XamlRoot).Any(p => p.Child is ContentDialog)) return;
        var confirm = new ContentDialog
        {
            XamlRoot = RootGrid.XamlRoot,
            Title = "投稿を削除",
            Content = "この投稿を削除しますか？",
            PrimaryButtonText = "削除",
            CloseButtonText = "キャンセル",
            DefaultButton = ContentDialogButton.Close
        };
        if (await ThemeService.ShowAsync(confirm) != ContentDialogResult.Primary || _workspace.AccountDid != post.Account.Did) return;
        try
        {
            if (ContentHost.Content is FeedView active) await active.Vm.DeletePostAsync(post.Id);
            else await post.Account.DeletePostAsync(post.Id);
            foreach (var window in OpenWindows)
            {
                foreach (var model in window._timelines.Values) model.RemoveDeleted(post.Id);
                if (window._workspace.Detail.Current is ConversationPage page && page.AnchorUri == post.Id)
                    window._workspace.Detail.Close();
                else if (window.DetailHost.Content is AuthorView profile) profile.RemoveDeleted(post.Id);
                else if (window.DetailHost.Content is ConversationPane thread) thread.RemoveDeleted(post.Id);
            }
        }
        catch { ToastCenter.Shared.Show(RootGrid.XamlRoot, "投稿を削除できませんでした"); }
    }

    private void OnSettingsClick(object sender, RoutedEventArgs e)
    {
        if (SettingsHost.Content is not null)
        {
            HideSettings();
            return;
        }
        SettingsHost.Content = new SettingsView();
        SettingsHost.Visibility = Visibility.Visible;
        Panes.Visibility = Visibility.Collapsed;
        UpdateLayout();
    }

    private void HideSettings()
    {
        SettingsHost.Visibility = Visibility.Collapsed;
        SettingsHost.Content = null;
        Panes.Visibility = Visibility.Visible;
        UpdateLayout();
    }

    private async Task OpenFilterEditorAsync(SavedFilterModel? editing)
    {
        var dialog = new FilterEditorDialog(editing) { XamlRoot = ContentHost.XamlRoot };
        var result = await ThemeService.ShowAsync(dialog);
        if (result != ContentDialogResult.Primary || dialog.Result is not { } filter) return;
        if (editing is null) _workspace.AddFilter(filter);
        else _workspace.UpdateFilter(filter);
    }

    private void SaveFilters()
    {
        _filterStore?.Save(_workspace.Filters);
    }

    private async Task ShowSelectedAsync()
    {
        if (_workspace.Account is not { } account || _notifications is null) return;
        var tab = _workspace.Selected;
        _notifications.SetActive(tab.Kind == WorkspaceTabKind.Notifications);
        if (tab.Kind == WorkspaceTabKind.Notifications)
        {
            if (ContentHost.Content is NotificationsView previous && previous.Vm == _notifications) return;
            var notifications = new NotificationsView(_workspace, _notifications);
            ShowTimeline(notifications);
            await notifications.LoadAsync();
            return;
        }

        if (tab is { Kind: WorkspaceTabKind.Search, Filter: null })
        {
            ShowTimeline(new TextBlock
            {
                Text = "キーワードを入力して Enter で検索します",
                TextWrapping = TextWrapping.Wrap, Margin = new Thickness(24, 60, 24, 0),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
                Foreground = (Brush)Application.Current.Resources["AppSecondaryTextBrush"],
            });
            return;
        }

        var query = tab.Filter?.ToSearchJson().ToJsonString();
        var key = (account.Did, tab.Kind, tab.Id, query);
        if (tab.Kind == WorkspaceTabKind.Search || !_timelines.TryGetValue(key, out var model))
        {
            model = tab switch
            {
                { SavedFeed: { } pin } => new(account, _workspace.Muted, cursor => account.SavedFeedLoadAsync(pin, cursor)),
                { Filter: { } filter } => new(account, _workspace.Muted, cursor => account.SearchLoadAsync(filter.ToSearchJson(), cursor)),
                _ => TimelineViewModel.Home(account, _workspace.Muted),
            };
            if (tab.Kind != WorkspaceTabKind.Search) _timelines[key] = model;
        }
        if (ContentHost.Content is FeedView current && current.Vm == model) return;
        var feed = new FeedView(model, _workspace);
        if (tab.Kind == WorkspaceTabKind.Search) feed.ConfigureSearch(tab.Filter!.Name, SearchBox);
        // Install the account's view before any await. A late page can update only its own model.
        ShowTimeline(feed);
        await feed.LoadAsync();
    }

    private void BeginSearch()
    {
        if (_workspace.Account is null || ShellRoot.Visibility != Visibility.Visible) return;
        if (SettingsHost.Visibility == Visibility.Visible) HideSettings();
        _workspace.BeginSearch();
    }

    private bool _composingSearch;
    private int _searchComposition;
    private TextBox? _searchEditor;

    private void OnSearchFocus(object sender, RoutedEventArgs e)
    {
        // AutoSuggestBox hosts the TextBox that receives IME composition events.
        if (ViewTree.Find<TextBox>(SearchBox) is not { } editor || editor == _searchEditor) return;
        _searchEditor = editor;
        editor.TextCompositionStarted += (_, _) => { _searchComposition++; _composingSearch = true; };
        editor.TextCompositionEnded += (_, _) =>
        {
            var current = _searchComposition;
            DispatcherQueue.TryEnqueue(() => { if (current == _searchComposition) _composingSearch = false; });
        };
    }

    private void OnSearchSubmitted(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        if (_composingSearch) return;
        BeginSearch();
        _workspace.OpenSearch(args.QueryText);
    }

    private void ShowTimeline(UIElement timeline) => ContentHost.Content = timeline;

    // -- Detail pane --

    /// Show the page the detail pane now holds, or its empty state. Only the pane is
    /// rebuilt; the timeline column is never touched, so it keeps its scroll position.
    private void ShowDetail()
    {
        var page = _workspace.Detail.Current;
        // The shown page with another tab: switch views without reloading it.
        if (page is null || !ReferenceEquals(page, _shownDetailPage))
        {
            if (DetailHost.Content is AuthorView previous) previous.Close();
            _shownDetailPage = page;
            if (page is not null && ContentHost.Visibility == Visibility.Visible)
                _returnFocus = FocusManager.GetFocusedElement(RootGrid.XamlRoot) as UIElement;
            UpdateLayout();
            if (_overlay && page is not null) DetailClose.Focus(FocusState.Programmatic);
            if (page is null && Editor is null) RestoreRowFocus();
            DetailHost.Content = page is not null && _workspace.Account is { } account
                ? BuildDetailView(page, account)
                : null;
        }
        var tab = _workspace.Detail.Tab;
        var author = page is AuthorPage;
        DetailHeading.Text = author ? "プロフィール" : tab == Core.DetailTab.Record ? "レコード" : "会話";
        SwitchDetail.Visibility = author ? Visibility.Collapsed : Visibility.Visible;
        DetailMore.Visibility = author ? Visibility.Visible : Visibility.Collapsed;
        SwitchDetail.Content = tab == Core.DetailTab.Record ? "会話" : "レコード";
        AutomationProperties.SetName(SwitchDetail, $"{SwitchDetail.Content}を表示");
        if (DetailHost.Content is ConversationPane conversation) conversation.Show(tab);
    }

    private DetailPage? _shownDetailPage;

    private void OnSwitchDetail(object sender, RoutedEventArgs e) =>
        _workspace.Detail.ShowTab(_workspace.Detail.Tab == Core.DetailTab.Record
            ? Core.DetailTab.Thread : Core.DetailTab.Record);

    private void OnDetailMore(object sender, RoutedEventArgs e)
    {
        if (DetailHost.Content is AuthorView author) author.ShowMore(DetailMore);
    }

    private UIElement BuildDetailView(DetailPage page, IAccountClient account)
    {
        switch (page)
        {
            case ConversationPage conversation:
                return new ConversationPane(new ThreadViewModel(account, conversation.AnchorUri), conversation, _workspace);
            case AuthorPage author:
                var view = new AuthorView(author.Author, account, _workspace);
                DetailMore.IsEnabled = false;
                _ = LoadAuthorAsync(author, view);
                return view;
            default:
                throw new ArgumentOutOfRangeException(nameof(page));
        }
    }

    private async Task LoadAuthorAsync(AuthorPage page, AuthorView view)
    {
        await view.LoadAsync();
        if (ReferenceEquals(_workspace.Detail.Current, page)) DetailMore.IsEnabled = page.Author.Profile is not null;
    }

    private void OnDetailCloseClick(object sender, RoutedEventArgs e) => _workspace.Detail.Close();

    private void OnWindowShortcut(object sender, KeyRoutedEventArgs e)
    {
        // The search editor can have keyboard focus even while Following is visible.
        if (e.Key is not (VirtualKey.N or VirtualKey.F) || !IsKeyDown(VirtualKey.Control) ||
            IsKeyDown(VirtualKey.Shift) || IsKeyDown(VirtualKey.Menu) ||
            ShellRoot.Visibility != Visibility.Visible || Lightbox.Visibility == Visibility.Visible) return;
        var focus = FocusManager.GetFocusedElement(RootGrid.XamlRoot);
        if (focus is RichEditBox or PasswordBox || focus is TextBox field && field != _searchEditor) return;
        e.Handled = true;
        if (e.Key == VirtualKey.N) _workspace.Compose();
        else
        {
            BeginSearch();
            SearchBox.Focus(FocusState.Keyboard);
        }
    }

    private void OnRootKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (Lightbox.Visibility == Visibility.Visible)
        {
            switch (e.Key)
            {
                case VirtualKey.Escape: CloseLightbox(); break;
                case VirtualKey.Left: ShowImage(_imageIndex - 1); break;
                case VirtualKey.Right: ShowImage(_imageIndex + 1); break;
                default: return;
            }
            e.Handled = true;
            return;
        }
        if (FocusManager.GetFocusedElement(RootGrid.XamlRoot) is TextBox or RichEditBox or PasswordBox) return;
        if (ShellRoot.Visibility == Visibility.Visible && IsKeyDown(VirtualKey.Control) && !IsKeyDown(VirtualKey.Shift))
        {
            switch (e.Key)
            {
                // Ctrl+R, the macOS 新着を読み込む ⌘R, as the timeline's 更新 button.
                case VirtualKey.R:
                    _ = ReloadTimelineAsync();
                    e.Handled = true;
                    return;
                // Ctrl+1…Ctrl+9, the macOS ⌘1…⌘9: the first nine sidebar rows, in the
                // order Ctrl+Shift+J/K cycles.
                case >= VirtualKey.Number1 and <= VirtualKey.Number9:
                    SelectRow(e.Key - VirtualKey.Number1);
                    e.Handled = true;
                    return;
            }
        }
        if (!IsCtrlShiftDown()) return;
        switch (e.Key)
        {
            case VirtualKey.J:
                _workspace.SelectNextTab();
                e.Handled = true;
                break;
            case VirtualKey.K:
                _workspace.SelectPreviousTab();
                e.Handled = true;
                break;
            case VirtualKey.N:
                OpenNewWindow();
                e.Handled = true;
                break;
        }
    }

    private void SelectRow(int index)
    {
        if (index >= _workspace.Tabs.Count) return;
        if (_workspace.Selected == _workspace.Tabs[index])
        {
            HideSettings();
            if (_overlay)
            {
                _workspace.Detail.Close();
                _ = CloseComposerAsync();
            }
            return;
        }
        _workspace.Selected = _workspace.Tabs[index];
    }

    private Task ReloadTimelineAsync() => ContentHost.Content switch
    {
        FeedView feed => feed.Vm.AcceptAsync(),
        NotificationsView notifications => notifications.Vm.AcceptAsync(),
        _ => Task.CompletedTask,
    };

    /// Open another independent workspace window over the same session
    /// (Ctrl+Shift+N), the Windows analogue of a macOS WindowGroup window.
    private void OpenNewWindow()
    {
        var window = new MainWindow(isPrimary: false);
        window.Activate();
    }

    /// Bring the last active window to the front when the app is launched again.
    public static void BringToFront()
    {
        var window = _activeWindow ?? OpenWindows.FirstOrDefault();
        window?.Activate();
    }

    private static bool IsCtrlShiftDown() => IsKeyDown(VirtualKey.Control) && IsKeyDown(VirtualKey.Shift);

    private static bool IsKeyDown(VirtualKey key) =>
        InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(CoreVirtualKeyStates.Down);

    /// Tell the user, once, why the switch to the C# core signed them out (Phase 4).
    /// It runs after the window's content has loaded, since a dialog needs its XamlRoot.
    public async void ShowSignInAgainNotice()
    {
        try
        {
            if (!RootGrid.IsLoaded)
            {
                var loaded = new TaskCompletionSource();
                RoutedEventHandler? onLoaded = null;
                onLoaded = (_, _) => { RootGrid.Loaded -= onLoaded; loaded.TrySetResult(); };
                RootGrid.Loaded += onLoaded;
                await loaded.Task;
            }
            await ThemeService.ShowAsync(new ContentDialog
            {
                XamlRoot = RootGrid.XamlRoot,
                Title = "もう一度サインインしてください",
                Content = "サインイン情報の保存方法が変わったため、以前のサインイン情報は使えなくなりました。お手数ですが、もう一度サインインしてください。",
                CloseButtonText = "OK",
                DefaultButton = ContentDialogButton.Close
            });
        }
        catch (Exception ex) { AppLog.Write("sign-in notice failed", ex); }
    }

    private void ShowFatal(string message)
    {
        LoginHost.Content = new TextBlock
        {
            Text = message,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(24),
            VerticalAlignment = VerticalAlignment.Center
        };
        LoginHost.Visibility = Visibility.Visible;
        ShellRoot.Visibility = Visibility.Collapsed;
    }
}
