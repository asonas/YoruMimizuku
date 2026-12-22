using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace YoruMimizuku.App.Views;

/// <summary>Find the control hosted by a WinUI control template after it has loaded.</summary>
internal static class ViewTree
{
    public static T? Find<T>(DependencyObject root) where T : DependencyObject
    {
        if (root is T control) return control;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
            if (Find<T>(VisualTreeHelper.GetChild(root, i)) is { } found) return found;
        return null;
    }
}
