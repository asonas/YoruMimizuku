using System;
using System.Collections.Generic;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.ViewModels;
using YoruMimizuku.Core;

namespace YoruMimizuku.App.Views;

internal static class PostImageStrip
{
    // The open and ALT buttons are siblings so keyboard users can reach either action.
    public static void Populate(Grid host, IReadOnlyList<PostImageDto> images, WorkspaceViewModel workspace)
    {
        var (shown, height, hidden) = TimelineLayout.ImageStrip(images.Count);
        host.ColumnSpacing = 5;
        for (int i = 0; i < shown; i++)
        {
            host.ColumnDefinitions.Add(new ColumnDefinition());
            var index = i;
            var image = images[index];
            var more = index == shown - 1 ? hidden : 0;
            var button = new Button
            {
                HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Stretch,
                HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Stretch,
                Padding = new Thickness(0), BorderThickness = new Thickness(0), MinWidth = 0,
                CornerRadius = new CornerRadius(8)
            };
            var label = string.IsNullOrWhiteSpace(image.Alt) ? $"画像 {index + 1}" : image.Alt;
            if (more > 0) label += $"、ほか {more} 枚";
            AutomationProperties.SetName(button, label);
            ToolTipService.SetToolTip(button, label);
            button.Click += (_, _) => workspace.OpenImages(images, index);

            var tile = new Grid { Height = height, CornerRadius = new CornerRadius(8) };
            var face = new Grid { CornerRadius = new CornerRadius(8) };
            if (Uri.TryCreate(image.ThumbUrl ?? image.FullsizeUrl, UriKind.Absolute, out var url))
                face.Background = new ImageBrush { ImageSource = new BitmapImage(url), Stretch = Stretch.UniformToFill };
            if (more > 0)
                face.Children.Add(new Border
                {
                    Background = new SolidColorBrush(ColorHelper.FromArgb(128, 0, 0, 0)),
                    Child = new TextBlock
                    {
                        Text = $"+{more}", Foreground = new SolidColorBrush(Colors.White), FontSize = 17,
                        FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                    },
                });
            button.Content = face;
            tile.Children.Add(button);
            if (!string.IsNullOrWhiteSpace(image.Alt)) tile.Children.Add(FeedView.AltButton(image.Alt));
            Grid.SetColumn(tile, i);
            host.Children.Add(tile);
        }
    }
}
