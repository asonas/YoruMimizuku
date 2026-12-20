using System;
using System.Threading.Tasks;
using Microsoft.UI.Input;
using Windows.System;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;

namespace YoruMimizuku.App.Views;

public sealed partial class NotificationsView : UserControl
{
    public NotificationsViewModel Vm { get; }
    private readonly WorkspaceViewModel _workspace;

    public NotificationsView(WorkspaceViewModel workspace, NotificationsViewModel vm)
    {
        _workspace = workspace;
        Vm = vm;
        InitializeComponent();
        _ = new ReadingList<NotificationGroupDto>(List, Vm.Items, group => group.Id, Vm.Reading);
    }

    public Task LoadAsync() => Vm.LoadAsync();

    private async void OnIncomingClick(object sender, RoutedEventArgs e)
    {
        if (!Vm.Reading.Return()) await Vm.AcceptAsync();
    }

    private void OnNotificationTapped(object sender, TappedRoutedEventArgs e)
    {
        if (e.Handled || sender is not FrameworkElement { Tag: NotificationGroupDto group }) return;
        List.SelectedItem = group;
        Open(group);
    }

    private void OnListKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key is not (VirtualKey.J or VirtualKey.K) || Vm.Items.Count == 0 ||
            IsDown(VirtualKey.Control) || IsDown(VirtualKey.Menu) || PostBody.Editing(XamlRoot)) return;
        e.Handled = true;
        var index = Math.Clamp(List.SelectedIndex + (e.Key == VirtualKey.J ? 1 : -1), 0, Vm.Items.Count - 1);
        List.SelectedIndex = index;
        List.ScrollIntoView(Vm.Items[index]);
        Open(Vm.Items[index]);

        static bool IsDown(VirtualKey key) =>
            InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
    }

    private void Open(NotificationGroupDto group)
    {
        if (group.TargetUri is { } uri)
            _workspace.OpenConversation(uri, group.LeadActor?.DisplayName ?? "会話");
        else if (group.Reason == "follow" && group.LeadActor is { } actor)
            _workspace.OpenAuthor(actor.Did ?? actor.Handle, actor.Handle, actor.DisplayName, actor.AvatarUrl);
    }

    private void OnActorAvatarTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: NotificationGroupDto group } &&
            group.LeadActor is { } actor)
        {
            e.Handled = true;
            _workspace.OpenAuthor(actor.Did ?? actor.Handle, actor.Handle, actor.DisplayName, actor.AvatarUrl);
        }
    }
}
