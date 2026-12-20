using System;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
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

    public AuthorView(AuthorViewModel vm, IAccountClient account, WorkspaceViewModel workspace)
    {
        _vm = vm;
        _account = account;
        _workspace = workspace;
        InitializeComponent();
        RenderHeader();
    }

    public async Task LoadAsync()
    {
        _feed = new FeedView(_vm.FeedFor(_account, _workspace.Muted), _workspace);
        FeedHost.Content = _feed;
        await Task.WhenAll(_vm.LoadProfileAsync(_account), _feed.LoadAsync());
        RenderHeader();
    }

    public void RemoveDeleted(string id) => _feed?.Vm.RemoveDeleted(id);

    private void OnMore(object sender, RoutedEventArgs e)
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
        flyout.ShowAt(More);
    }

    private void RenderHeader()
    {
        if (_vm.Profile is { } profile)
        {
            More.Content = profile.Did == _account.Did ? "リストに追加" : "リスト・ミュート";
            More.Visibility = Visibility.Visible;
        }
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
}
