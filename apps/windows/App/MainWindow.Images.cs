using System;
using System.Collections.Generic;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media.Imaging;
using YoruMimizuku.App.Interop;

namespace YoruMimizuku.App;

public sealed partial class MainWindow
{
    private readonly List<(Uri Url, string Alt)> _images = [];
    private int _imageIndex;
    private UIElement? _imageFocus;

    private void OpenImages(IReadOnlyList<PostImageDto> images, int index)
    {
        _images.Clear();
        var start = -1;
        for (int i = 0; i < images.Count; i++)
        {
            var image = images[i];
            if (!Uri.TryCreate(image.FullsizeUrl ?? image.ThumbUrl, UriKind.Absolute, out var url)) continue;
            if (i == index) start = _images.Count;
            _images.Add((url, image.Alt));
        }
        if (start < 0) return;
        _imageFocus = FocusManager.GetFocusedElement(RootGrid.XamlRoot) as UIElement;
        Lightbox.Visibility = Visibility.Visible;
        ShowImage(start);
        Lightbox.Focus(FocusState.Programmatic);
    }

    private void ShowImage(int index)
    {
        if (index < 0 || index >= _images.Count) return;
        _imageIndex = index;
        var (url, alt) = _images[index];
        LightboxImage.Source = new BitmapImage(url);
        ImagePosition.Text = $"{index + 1} / {_images.Count}";
        AutomationProperties.SetName(LightboxImage, string.IsNullOrEmpty(alt) ? $"画像 {index + 1}" : alt);
        LightboxPrev.Visibility = index > 0 ? Visibility.Visible : Visibility.Collapsed;
        LightboxNext.Visibility = index + 1 < _images.Count ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnLightboxPrev(object sender, RoutedEventArgs e) => ShowImage(_imageIndex - 1);
    private void OnLightboxNext(object sender, RoutedEventArgs e) => ShowImage(_imageIndex + 1);
    private void OnLightboxClose(object sender, RoutedEventArgs e) => CloseLightbox();
    private void OnLightboxTapped(object sender, TappedRoutedEventArgs e) => CloseLightbox();

    private void CloseLightbox()
    {
        Lightbox.Visibility = Visibility.Collapsed;
        LightboxImage.Source = null;
        _images.Clear();
        if (_imageFocus?.XamlRoot is not null) _imageFocus.Focus(FocusState.Programmatic);
        _imageFocus = null;
    }
}
