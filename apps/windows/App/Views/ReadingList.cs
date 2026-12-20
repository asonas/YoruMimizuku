using System;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using System.Linq;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Foundation;
using YoruMimizuku.App.ViewModels;
using ReadingPosition = YoruMimizuku.Core.ReadingPosition;

namespace YoruMimizuku.App.Views;

/// <summary>Anchor a virtualized WinUI list by row identity and measured viewport offset.
/// Only collection changes rebuild the snapshot used to find a deleted row's neighbors.</summary>
internal sealed class ReadingList<T> where T : class
{
    private readonly ListView _list;
    private readonly ObservableCollection<T> _items;
    private readonly Func<T, string> _key;
    private readonly ReadingState _state;
    private string[]? _order;
    private ScrollViewer? _scroll;
    private bool _restoring;
    private bool _captureQueued;
    private int _operation;
    public event Action? NearEnd;

    public ReadingList(ListView list, ObservableCollection<T> items, Func<T, string> key, ReadingState state)
    {
        _list = list;
        _items = items;
        _key = key;
        _state = state;
        list.Loaded += OnLoaded;
        list.Unloaded += OnUnloaded;
    }

    private string[] Order => _order ??= _items.Select(_key).ToArray();

    private void OnLoaded(object sender, RoutedEventArgs args)
    {
        if (_scroll is not null || FindScrollViewer(_list) is not { } scroll) return;
        _scroll = scroll;
        _order = null;
        scroll.ViewChanged += OnViewChanged;
        _list.SizeChanged += OnSizeChanged;
        if (_list.ItemsPanelRoot is FrameworkElement panel) panel.SizeChanged += OnSizeChanged;
        _items.CollectionChanged += OnChanged;
        _state.Navigate += Restore;
        if (_state.Selection is { } selected && _list.SelectionMode == ListViewSelectionMode.Single)
            _list.SelectedIndex = Array.IndexOf(Order, selected);
        Restore(_state.Position);
    }

    private void OnUnloaded(object sender, RoutedEventArgs args)
    {
        if (_scroll is null) return;
        _state.Selection = _list.SelectedItem is T item ? _key(item) : null;
        _operation++;
        _captureQueued = false;
        _scroll.ViewChanged -= OnViewChanged;
        _scroll = null;
        _list.SizeChanged -= OnSizeChanged;
        if (_list.ItemsPanelRoot is FrameworkElement panel) panel.SizeChanged -= OnSizeChanged;
        _items.CollectionChanged -= OnChanged;
        _state.Navigate -= Restore;
    }

    private void OnChanged(object? sender, NotifyCollectionChangedEventArgs args)
    {
        _order = null;
        if (!_restoring) Restore(_state.Position);
    }

    private void OnSizeChanged(object sender, SizeChangedEventArgs args)
    {
        // The panel also changes size as it refines the estimated scroll range.
        // Only correct a real displacement, and never fight a scroll in progress.
        if (_restoring || _captureQueued || _scroll is null || _state.Position is not { } position) return;
        if (sender is ItemsStackPanel)
        {
            if (_list.ContainerFromIndex(position.First) is not FrameworkElement row) return;
            var actual = row.TransformToVisual(_scroll).TransformPoint(new Point()).Y;
            if (Math.Abs(actual - position.Top) < 0.75) return;
        }
        Restore(position);
    }

    private void OnViewChanged(object? sender, ScrollViewerViewChangedEventArgs args)
    {
        if (_restoring || _scroll is null) return;
        // FirstVisibleIndex can still describe the previous frame during ViewChanged.
        if (!_captureQueued)
        {
            _captureQueued = true;
            _list.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () =>
            {
                if (!_restoring && _scroll is not null)
                {
                    _list.UpdateLayout();
                    Capture();
                }
                _captureQueued = false;
            });
        }
        if (!args.IsIntermediate && _scroll.VerticalOffset >= _scroll.ScrollableHeight - 600)
            NearEnd?.Invoke();
    }

    private void Capture()
    {
        if (_scroll is null || _list.ItemsPanelRoot is not ItemsStackPanel panel) return;
        var first = Math.Max(0, panel.FirstVisibleIndex);
        for (var i = first; i <= panel.LastVisibleIndex && i < _items.Count; i++)
        {
            if (_list.ContainerFromIndex(i) is not FrameworkElement row) continue;
            var top = row.TransformToVisual(_scroll).TransformPoint(new Point()).Y;
            if (top + row.ActualHeight <= 0 || top >= _scroll.ViewportHeight) continue;
            _state.Position = new ReadingPosition(Order, i, top);
            return;
        }
    }

    private void Restore(ReadingPosition? position)
    {
        var operation = ++_operation;
        _restoring = true;
        // Coalesce insert/move batches, then measure the target's real container.
        _list.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () =>
        {
            if (operation != _operation || _scroll is null) return;
            if (position?.Resolve(Order) is { } target)
            {
                _list.UpdateLayout();
                if (target.Index >= _items.Count) { Finish(); return; }
                if (_list.ContainerFromIndex(target.Index) is null)
                    _list.ScrollIntoView(_items[target.Index], ScrollIntoViewAlignment.Leading);
                Align(target.Index, target.Top, 0);
            }
            else
            {
                _scroll.ChangeView(null, 0, null, true);
                Finish();
            }
        });

        void Align(int index, double requestedTop, int attempt)
        {
            if (operation != _operation || _scroll is null) return;
            _list.UpdateLayout();
            if (_list.ContainerFromIndex(index) is FrameworkElement row)
            {
                var top = row.TransformToVisual(_scroll).TransformPoint(new Point()).Y;
                var delta = top - Math.Max(requestedTop, 1 - row.ActualHeight);
                if (Math.Abs(delta) < 0.75) { Finish(); return; }
                _scroll.ChangeView(null, Math.Max(0, _scroll.VerticalOffset + delta), null, true);
            }
            if (attempt < 3)
                _list.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () => Align(index, requestedTop, attempt + 1));
            else Finish();
        }

        void Finish()
        {
            if (operation != _operation) return;
            _list.UpdateLayout();
            _restoring = false;
            Capture();
        }
    }

    private static ScrollViewer? FindScrollViewer(DependencyObject root)
    {
        if (root is ScrollViewer sv) return sv;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var result = FindScrollViewer(VisualTreeHelper.GetChild(root, i));
            if (result is not null) return result;
        }
        return null;
    }
}
