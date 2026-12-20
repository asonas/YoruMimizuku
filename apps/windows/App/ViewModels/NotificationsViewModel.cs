using System;
using System.Collections.ObjectModel;
using System.Linq;
using System.Threading.Tasks;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Mvvm;

namespace YoruMimizuku.App.ViewModels;

public sealed class NotificationsViewModel : ObservableObject
{
    public ObservableCollection<NotificationGroupDto> Items { get; } = new();

    private bool _isLoading;
    public bool IsLoading { get => _isLoading; private set => SetProperty(ref _isLoading, value); }

    private string? _errorMessage;
    public string? ErrorMessage { get => _errorMessage; private set => SetProperty(ref _errorMessage, value); }

    private int _unreadCount;
    public int UnreadCount { get => _unreadCount; private set => SetProperty(ref _unreadCount, value); }

    public ReadingState Reading { get; } = new();
    private readonly Core.PendingRows<NotificationGroupDto> _pending = new(g => g.Id);
    private bool _loaded;
    private Task? _poll;
    private bool _isActive;
    private string? _latestId;
    private string? _lastSeenTopId;

    private readonly IAccountClient _account;
    public NotificationsViewModel(IAccountClient account) { _account = account; }

    public Task LoadAsync()
    {
        if (_poll is not { IsCompleted: false }) _poll = ReceiveAsync();
        return _poll;
    }

    private async Task ReceiveAsync()
    {
        IsLoading = !_loaded;
        ErrorMessage = null;
        try
        {
            var groups = await _account.NotificationsLoadAsync();
            _latestId = groups.FirstOrDefault()?.Id;
            if (!_loaded)
            {
                foreach (var group in groups) Items.Add(group);
                _loaded = true;
                MarkSeen();
                return;
            }
            // Another like of the same post updates a group in place on acceptance.
            var current = Items.ToDictionary(g => g.Id);
            _pending.Receive(groups.Where(g => !current.TryGetValue(g.Id, out var shown) ||
                g.LatestCreatedAt != shown.LatestCreatedAt), []);
            Reading.PendingCount = _pending.Count;
            if (_isActive) MarkSeen();
            else UnreadCount = UnreadCounter.Count(groups.Select(g => g.Id), _lastSeenTopId);
        }
        catch (Exception ex) { ErrorMessage = ex.Message; }
        finally { IsLoading = false; }
    }

    public async Task AcceptAsync()
    {
        if (_pending.Count == 0) await LoadAsync();
        if (_pending.Count == 0) return;
        Reading.Remember();
        var index = 0;
        foreach (var group in _pending.Take())
        {
            if (Items.FirstOrDefault(g => g.Id == group.Id) is { } old) Items.Remove(old);
            Items.Insert(index++, group);
        }
        Reading.PendingCount = 0;
        MarkSeen();
        Reading.ShowHead();
    }

    public void SetActive(bool active)
    {
        _isActive = active;
        if (active) MarkSeen();
    }

    public void MarkSeen()
    {
        _lastSeenTopId = _latestId;
        UnreadCount = 0;
    }
}
