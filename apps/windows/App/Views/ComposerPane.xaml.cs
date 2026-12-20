using System;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading.Tasks;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Storage;
using Windows.Storage.FileProperties;
using Windows.Storage.Pickers;
using Windows.Storage.Streams;
using Windows.System;
using Windows.UI.Core;
using YoruMimizuku.App.Interop;
using YoruMimizuku.App.Services;
using YoruMimizuku.App.ViewModels;
using YoruMimizuku.Core;

namespace YoruMimizuku.App.Views;

public sealed partial class ComposerPane : UserControl
{
    private readonly Window _owner;
    private readonly DispatcherTimer _saveTimer = new() { Interval = TimeSpan.FromMilliseconds(450) };
    private bool _picking;
    private bool _confirming;
    private int _composition;
    private string? _pickerError;
    private string? _progress;
    private BitmapImage? _poster;
    internal ComposerViewModel Vm { get; }
    internal event Action? CloseRequested;
    internal event Action? DraftsChanged;
    internal event Action? Posted;

    public ComposerPane(Window owner, ComposerViewModel vm, string sender, ImageSource? avatar, PostImageDto? photo)
    {
        _owner = owner;
        Vm = vm;
        InitializeComponent();
        var reply = vm.Post.Reply is not null;
        var quote = vm.Post.Quote is not null;
        Heading.Text = quote ? "引用して投稿" : reply ? "返信" : "新規投稿";
        KindIcon.Glyph = quote ? "\uE8EE" : reply ? "\uE8BD" : "\uE70F";
        Avatar.DisplayName = sender;
        Avatar.ProfilePicture = avatar;
        Sender.Text = sender;
        AutomationProperties.SetName(Sender, $"投稿元 {sender}");
        ToolTipService.SetToolTip(Sender, vm.Did);

        var target = vm.TargetLabel?.Split('\n', 2);
        if (reply)
        {
            ReplyTo.Visibility = Visibility.Visible;
            ReplyTo.Text = $"返信先  {target?[0] ?? vm.Post.Reply!.Parent.Uri}";
            ToolTipService.SetToolTip(ReplyTo, vm.Post.Reply!.Parent.Uri);
            Body.PlaceholderText = "返信を書く";
            Body.MinHeight = 84;
            Header.MinHeight = 44;
            Fields.Padding = new Thickness(18, 10, 18, 0);
            Fields.Spacing = 6;
            Avatar.Width = Avatar.Height = 26;
        }
        else if (quote)
        {
            Quote.Visibility = Visibility.Visible;
            QuotedBy.Text = target?[0] ?? vm.Post.Quote!.Uri;
            ToolTipService.SetToolTip(QuotedBy, vm.Post.Quote!.Uri);
            QuotedBody.Text = target is { Length: 2 } ? target[1] : "";
            if (Uri.TryCreate(photo?.ThumbUrl, UriKind.Absolute, out var url))
            {
                QuotedPhoto.Visibility = Visibility.Visible;
                QuoteImage.Source = new BitmapImage(url);
                AutomationProperties.SetName(QuoteImage, photo!.Alt);
                QuoteImage.ImageFailed += (_, _) => QuotedPhoto.Visibility = Visibility.Collapsed;
            }
        }

        Body.Text = vm.Text;
        Body.SelectionStart = Body.Text.Length;
        TrackComposition(Body);
        BuildMedia();
        vm.PropertyChanged += (_, _) => Render();
        _saveTimer.Tick += async (_, _) =>
        {
            _saveTimer.Stop();
            if (Vm.IsBusy || Vm.IsClosed || Vm.IsComposing) return;
            if (await Vm.SaveAsync()) DraftsChanged?.Invoke();
            else Alert.StartBringIntoView();
        };
        Loaded += (_, _) => FocusEditor();
        Render();
        if (quote && !Vm.IsSaved) ScheduleSave();
    }

    internal void FocusEditor()
    {
        if (Vm.HasPending) Submit.Focus(FocusState.Programmatic);
        else Body.Focus(FocusState.Programmatic);
    }

    private void Render()
    {
        bool enabled = !_picking && !Vm.IsBusy && !Vm.IsClosed;
        Body.IsReadOnly = !Vm.CanEdit;
        Media.IsHitTestVisible = enabled;
        foreach (Grid row in Media.Children)
        {
            foreach (var field in row.Children)
            {
                if (field is TextBox alt) alt.IsReadOnly = !Vm.CanEdit;
                else if (field is Button remove) remove.IsEnabled = enabled && Vm.CanEdit;
            }
        }
        AddImage.IsEnabled = enabled && Vm.CanAddImage;
        AddVideo.IsEnabled = enabled && Vm.CanAddVideo;
        CloseEditor.IsEnabled = Keep.IsEnabled = enabled;
        Discard.IsEnabled = enabled && (Vm.HasContent || Vm.IsSaved || Vm.HasPending);
        Remaining.Text = $"残り {Vm.Post.Remaining} 文字";
        Submit.IsEnabled = enabled && !Vm.NeedsLogin && (Vm.HasPending || Vm.CanSubmit);
        Submit.Content = Vm.CanResend ? "同じキーで再送" : Vm.HasPending ? "結果を確認"
            : Vm.ErrorMessage is not null ? "再送信" : Vm.Post.Reply is not null ? "返信" : "投稿";
        ToolTipService.SetToolTip(Submit, Vm.HasPending ? Submit.Content : "投稿 (Ctrl+Enter)");
        var error = Vm.SaveError ?? _pickerError ?? Vm.Post.ValidationError ?? Vm.ErrorMessage;
        Error.Text = error ?? "";
        Alert.Visibility = error is null ? Visibility.Collapsed : Visibility.Visible;
        Status.Text = _progress ?? (Vm.CanResend ? "元の投稿は見つかりませんでした。再送時にもう一度確認します。"
            : Vm.HasPending ? "送信結果が不明です。元の投稿を確認してください。"
            : Vm.IsSaved ? "下書きを保存しました" : Vm.HasContent ? "未保存" : "");
        Status.Visibility = Status.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void TrackComposition(TextBox field)
    {
        field.TextCompositionStarted += (_, _) =>
        {
            ++_composition;
            Vm.IsComposing = true;
            _saveTimer.Stop();
        };
        field.TextCompositionEnded += (_, _) =>
        {
            var current = _composition;
            // Do not treat the keystroke that committed a conversion as a shortcut.
            DispatcherQueue.TryEnqueue(() =>
            {
                if (current != _composition) return;
                Vm.IsComposing = false;
                ScheduleSave();
            });
        };
    }

    // TextChanged may run after a click or a close. Capture the edit synchronously.
    private void OnTextChanging(TextBox sender, TextBoxTextChangingEventArgs e)
    {
        var text = sender.Text.ReplaceLineEndings("\n");
        if (text == Vm.Text || !Vm.CanEdit) return;
        Vm.Text = text;
        ScheduleSave();
    }

    private void OnBodyKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Escape && !Vm.IsComposing)
        {
            e.Handled = true;
            CloseRequested?.Invoke();
        }
        if (e.Key != VirtualKey.Enter || _picking) return;
        var ctrl = InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(CoreVirtualKeyStates.Down);
        if (!Vm.CanSubmitOnEnter(ctrl, e.KeyStatus.WasKeyDown)) return;
        e.Handled = true;
        OnSubmit(this, e);
    }

    private void ScheduleSave()
    {
        _saveTimer.Stop();
        if (!Vm.IsComposing && !Vm.IsClosed && !Vm.IsSaved) _saveTimer.Start();
    }

    private async void OnSubmit(object sender, RoutedEventArgs e)
    {
        if (!Submit.IsEnabled || _picking || _confirming || Vm.IsBusy || Vm.IsComposing) return;
        _saveTimer.Stop();
        _pickerError = null;
        _progress = Vm.CanResend ? "再確認して送信中…" : Vm.HasPending ? "投稿結果を確認中…"
            : Vm.Post.Video is null ? "投稿中…" : "動画をアップロード・処理中…";
        bool success = Vm.CanResend ? await Vm.ResendAsync()
            : Vm.HasPending ? await Vm.CheckAsync() : await Vm.SubmitAsync();
        _progress = null;
        Render();
        DraftsChanged?.Invoke();
        if (success) Posted?.Invoke();
        else if (Alert.Visibility == Visibility.Visible) Alert.StartBringIntoView();
        else Status.StartBringIntoView();
    }

    private void OnClose(object sender, RoutedEventArgs e) => CloseRequested?.Invoke();

    internal async Task<bool> TryCloseAsync()
    {
        if (_picking || _confirming || Vm.IsBusy) return false;
        _saveTimer.Stop();
        if (await Vm.SaveForCloseAsync()) return true;
        _confirming = true;
        try
        {
            await ThemeService.ShowAsync(new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "下書きを保存できませんでした",
                Content = "原稿を残すため、編集画面を開いたままにします。保存を再試行するか、不要な場合は破棄してください。",
                CloseButtonText = "編集を続ける"
            });
        }
        finally { _confirming = false; }
        return false;
    }

    private async void OnDiscard(object sender, RoutedEventArgs e)
    {
        if (_picking || _confirming || Vm.IsBusy) return;
        _confirming = true;
        try
        {
            var dialog = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "下書きを破棄しますか？",
                Content = Vm.HasPending
                    ? "送信済みの可能性があります。原稿と照合用の情報を削除します。サーバーの投稿は削除されません。"
                    : "入力した本文と添付をこの端末から削除します。",
                PrimaryButtonText = "破棄する",
                CloseButtonText = "編集を続ける",
                DefaultButton = ContentDialogButton.Close
            };
            if (await ThemeService.ShowAsync(dialog) != ContentDialogResult.Primary) return;
            _saveTimer.Stop();
            if (!await Vm.DiscardAsync()) return;
        }
        finally { _confirming = false; }
        CloseRequested?.Invoke();
    }

    private async void OnAddImage(object sender, RoutedEventArgs e) => await PickAsync(video: false);
    private async void OnAddVideo(object sender, RoutedEventArgs e) => await PickAsync(video: true);

    private async Task PickAsync(bool video)
    {
        if (_picking || !(video ? Vm.CanAddVideo : Vm.CanAddImage)) return;
        _picking = true;
        _pickerError = null;
        Render();
        try
        {
            var picker = new FileOpenPicker();
            string[] extensions = video ? [".mp4", ".m4v", ".mov"] : [".png", ".jpg", ".jpeg"];
            foreach (var ext in extensions) picker.FileTypeFilter.Add(ext);
            WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(_owner));
            var file = await picker.PickSingleFileAsync();
            if (file is null) return;
            if (video)
            {
                var v = await VideoAttachment.LoadAsync(file);
                if (!Vm.SetVideo(new DraftVideo(v.Data, v.MimeType, v.Filename, "", v.Width, v.Height))) return;
                ScheduleSave();
                _poster = await PosterAsync(file);
            }
            else
            {
                var raw = await File.ReadAllBytesAsync(file.Path);
                var mime = file.FileType.Equals(".png", StringComparison.OrdinalIgnoreCase) ? "image/png" : "image/jpeg";
                var image = await ImageProcessing.PrepareAsync(raw, mime);
                if (image.Data.Length > PostDraft.MaxImageBytes)
                    throw new InvalidDataException("画像は1枚2 MBまでです。");
                if (!Vm.AddImage(new DraftImage(image.Data, image.MimeType, ""))) return;
                ScheduleSave();
            }
            BuildMedia();
            Media.StartBringIntoView();
        }
        catch (Exception ex)
        {
            _pickerError = ex is InvalidDataException ? ex.Message : "添付ファイルを読み込めませんでした。";
        }
        finally
        {
            _picking = false;
            Render();
            if (_pickerError is not null) Alert.StartBringIntoView();
        }
    }

    private void BuildMedia()
    {
        Media.Children.Clear();
        for (int i = 0; i < Vm.Images.Count; i++)
        {
            int index = i;
            var image = Vm.Images[i];
            var preview = Attachment($"画像 {i + 1}", image.Alt, alt =>
            {
                if (index >= Vm.Images.Count || Vm.Images[index].AssetId != image.AssetId) return;
                Vm.SetImageAlt(index, alt);
            }, () => Vm.RemoveImage(index));
            _ = LoadImageAsync(preview, image.Data);
        }
        if (Vm.Post.Video is { } video)
        {
            var preview = Attachment(video.Filename, video.Alt, Vm.SetVideoAlt, () =>
            {
                Vm.RemoveVideo();
                _poster = null;
            });
            preview.Source = _poster;
        }
        Media.Visibility = Media.Children.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        Render();
    }

    private Image Attachment(string label, string text, Action<string> changed, Action remove)
    {
        var row = new Grid { ColumnSpacing = 8 };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(64) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var thumbnail = new Grid { Height = 56, CornerRadius = new CornerRadius(6),
            Background = (Brush)Application.Current.Resources["AppRowHoverBrush"] };
        var image = new Image { Stretch = Stretch.UniformToFill };
        thumbnail.Children.Add(image);
        if (Vm.Post.Video is not null) thumbnail.Children.Add(new FontIcon { Glyph = "\uE768", FontSize = 18 });
        row.Children.Add(thumbnail);
        var alt = new TextBox
        {
            Header = label, Text = text, PlaceholderText = "代替テキスト", TextWrapping = TextWrapping.Wrap,
            MaxHeight = 132, FontSize = 13, IsReadOnly = !Vm.CanEdit
        };
        AutomationProperties.SetName(alt, $"{label} の代替テキスト");
        TrackComposition(alt);
        alt.TextChanging += (_, _) =>
        {
            if (!Vm.CanEdit || !alt.IsLoaded) return;
            changed(alt.Text);
            ScheduleSave();
        };
        Grid.SetColumn(alt, 1);
        row.Children.Add(alt);
        var button = new Button { Content = new FontIcon { Glyph = "\uE711", FontSize = 13 },
            Style = (Style)Resources["ComposerTool"] };
        AutomationProperties.SetName(button, $"{label} を取り外す");
        ToolTipService.SetToolTip(button, "添付を取り外す");
        button.Click += (_, _) =>
        {
            if (!Vm.CanEdit || _picking) return;
            remove();
            _pickerError = null;
            BuildMedia();
            ScheduleSave();
        };
        Grid.SetColumn(button, 2);
        row.Children.Add(button);
        Media.Children.Add(row);
        return image;
    }

    private static async Task LoadImageAsync(Image image, byte[] data)
    {
        try
        {
            using var stream = new InMemoryRandomAccessStream();
            await stream.WriteAsync(data.AsBuffer());
            stream.Seek(0);
            var bitmap = new BitmapImage { DecodePixelWidth = 160 };
            await bitmap.SetSourceAsync(stream);
            image.Source = bitmap;
        }
        catch { AutomationProperties.SetName(image, "プレビューを表示できません"); }
    }

    private static async Task<BitmapImage?> PosterAsync(StorageFile file)
    {
        try
        {
            using var thumbnail = await file.GetThumbnailAsync(ThumbnailMode.VideosView, 192);
            var bitmap = new BitmapImage();
            await bitmap.SetSourceAsync(thumbnail);
            return bitmap;
        }
        catch { return null; }
    }
}
