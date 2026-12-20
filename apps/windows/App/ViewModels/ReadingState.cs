using System;
using Microsoft.UI.Xaml;
using YoruMimizuku.App.Mvvm;
using YoruMimizuku.Core;

namespace YoruMimizuku.App.ViewModels;

/// <summary>Belongs to the timeline, so switching views keeps both reading positions.</summary>
public sealed class ReadingState : ObservableObject
{
    private int _pendingCount;
    private ReadingPosition? _returnTo;

    public ReadingPosition? Position { get; set; }
    public string? Selection { get; set; }
    public event Action<ReadingPosition?>? Navigate;

    public int PendingCount
    {
        get => _pendingCount;
        set { if (SetProperty(ref _pendingCount, value)) UpdateButton(); }
    }

    public Visibility ButtonVisibility => PendingCount > 0 || _returnTo is not null ? Visibility.Visible : Visibility.Collapsed;
    public string Label => _returnTo is null ? $"新着 {PendingCount} 件" :
        PendingCount == 0 ? "読んでいた位置へ" : $"読んでいた位置へ（新着 {PendingCount} 件）";

    public void Remember()
    {
        _returnTo = Position;
        UpdateButton();
    }

    public void ShowHead()
    {
        Position = null;
        Navigate?.Invoke(null);
    }

    public bool Return()
    {
        if (_returnTo is null) return false;
        Position = _returnTo;
        _returnTo = null;
        UpdateButton();
        Navigate?.Invoke(Position);
        return true;
    }

    private void UpdateButton()
    {
        OnPropertyChanged(nameof(Label));
        OnPropertyChanged(nameof(ButtonVisibility));
    }
}
