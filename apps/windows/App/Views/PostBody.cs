using System;
using System.Collections.Generic;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Controls.Primitives;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;

namespace YoruMimizuku.App.Views;

/// A post body as rich text: links open in the browser, hashtags open a filter,
/// and @mentions open the account in the detail pane, as on macOS.
internal static class PostBody
{
    public static bool Editing(XamlRoot root) =>
        FocusManager.GetFocusedElement(root) is TextBox or PasswordBox or RichEditBox;

    // Handle only unclaimed taps on a row. ListView.ItemClick fires independently
    // even when an image or another child has already handled the gesture.
    public static bool IsRowTap(FrameworkElement row, TappedRoutedEventArgs e)
    {
        if (e.Handled) return false;
        for (var node = e.OriginalSource as DependencyObject; node is not null && node != row; node = VisualTreeHelper.GetParent(node))
        {
            if (node is ButtonBase or PostActions or Hyperlink or TextBox) return false;
            if (node is RichTextBlock rich && (rich.Tag is Hyperlink || !string.IsNullOrEmpty(rich.SelectedText))) return false;
        }
        e.Handled = true;
        return true;
    }

    public static void Fill(RichTextBlock rich, IReadOnlyList<RichSegmentDto> segments, WorkspaceViewModel workspace)
    {
        rich.Foreground = (Brush)Application.Current.Resources["AppBodyBrush"];
        rich.SetBinding(RichTextBlock.FontSizeProperty, new Microsoft.UI.Xaml.Data.Binding
        {
            Source = Services.AppSettings.Shared,
            Path = new PropertyPath(nameof(Services.AppSettings.FontSize)),
            Mode = Microsoft.UI.Xaml.Data.BindingMode.OneWay
        });
        var linkBrush = (Brush)Application.Current.Resources["AppLinkBrush"];
        rich.Blocks.Clear();
        var paragraph = new Paragraph();
        foreach (var seg in segments)
        {
            switch (seg.Kind)
            {
                case "link" when TryUri(seg.Url, out var uri):
                    var link = new Hyperlink { NavigateUri = uri, Foreground = linkBrush };
                    link.Inlines.Add(new Run { Text = seg.Text });
                    paragraph.Inlines.Add(link);
                    break;
                case "tag":
                    var tagLink = new Hyperlink { Foreground = linkBrush };
                    tagLink.Inlines.Add(new Run { Text = seg.Text });
                    var tag = seg.Text.TrimStart('#');
                    tagLink.Click += (_, _) => workspace.OpenHashtagFilter(tag);
                    paragraph.Inlines.Add(tagLink);
                    break;
                case "mention" when TryUri(seg.Url, out var profileUri)
                                    && Core.RichText.MentionDid(profileUri) is { Length: > 0 } actor:
                    var mentionLink = new Hyperlink { Foreground = linkBrush };
                    mentionLink.Inlines.Add(new Run { Text = seg.Text });
                    var handle = seg.Text.TrimStart('@');
                    mentionLink.Click += (_, _) => workspace.OpenAuthor(actor, handle, "", null);
                    paragraph.Inlines.Add(mentionLink);
                    break;
                case "mention":
                    paragraph.Inlines.Add(new Run
                    {
                        Text = seg.Text,
                        Foreground = linkBrush
                    });
                    break;
                default:
                    paragraph.Inlines.Add(new Run { Text = seg.Text });
                    break;
            }
        }
        foreach (var inline in paragraph.Inlines)
        {
            if (inline is not Hyperlink target) continue;
            target.Click += (_, _) =>
            {
                rich.Tag = target;
                rich.DispatcherQueue.TryEnqueue(() => rich.Tag = null);
            };
        }
        rich.Blocks.Add(paragraph);
    }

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
