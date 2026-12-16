using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Media.Imaging;
using SwipeRoll.Win.Models;
using SwipeRoll.Win.Services;

namespace SwipeRoll.Win.Views;

public sealed class ThumbnailCardItem
{
    public required PhotoItem Photo { get; init; }
    public BitmapImage? Thumbnail { get; init; }
    public string MetaLine => $"{Photo.FormattedSize} · {Photo.CapturedAt:MM-dd HH:mm}";
}

public partial class DeleteReviewWindow : Window
{
    private readonly PhotoLibraryService _service;
    private readonly ObservableCollection<ThumbnailCardItem> _cards = new();

    public DeleteReviewWindow(PhotoLibraryService service)
    {
        InitializeComponent();
        _service = service;
        ThumbnailsItemsControl.ItemsSource = _cards;
        LoadThumbnails();
    }

    private void LoadThumbnails()
    {
        _cards.Clear();
        foreach (var photo in _service.PendingDelete)
        {
            _cards.Add(new ThumbnailCardItem
            {
                Photo = photo,
                Thumbnail = PhotoLibraryService.LoadBitmapUnlocked(photo.FullPath, 340)
            });
        }
        UpdateHeader();
    }

    private void UpdateHeader()
    {
        var count = _service.PendingDelete.Count;
        var bytes = PhotoItem.FormatBytes(_service.PendingDeleteBytes);
        SummaryText.Text = $"共 {count} 张待删照片，预计释放 {bytes}。点击单张缩略图右上角“保留”可移出待删列表。";
        ConfirmDeleteBtn.Content = $"确认移至回收站 ({count} 张)";
        ConfirmDeleteBtn.IsEnabled = count > 0;
    }

    private void RescueBtn_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button { Tag: PhotoItem photo })
        {
            _service.RescueFromPending(photo);
            var target = _cards.FirstOrDefault(c => c.Photo.Fingerprint == photo.Fingerprint);
            if (target != null) _cards.Remove(target);
            UpdateHeader();
        }
    }

    private void ConfirmDeleteBtn_Click(object sender, RoutedEventArgs e)
    {
        var count = _service.PendingDelete.Count;
        if (count == 0) return;

        var confirm = System.Windows.MessageBox.Show(
            $"确定将这 {count} 张照片（共 {PhotoItem.FormatBytes(_service.PendingDeleteBytes)}）移至 Windows 回收站吗？",
            "Windows 删除确认",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning
        );

        if (confirm != MessageBoxResult.Yes) return;

        var (deleted, freed, errors) = _service.CommitDeleteToRecycleBin();
        if (errors.Count > 0)
        {
            System.Windows.MessageBox.Show(
                $"已移至回收站 {deleted} 张，另有 {errors.Count} 张未能删除：\n" + string.Join("\n", errors.Take(5)),
                "部分完成",
                MessageBoxButton.OK,
                MessageBoxImage.Warning
            );
        }
        else
        {
            System.Windows.MessageBox.Show(
                $"已将 {deleted} 张照片安全移至 Windows 回收站，释放 {PhotoItem.FormatBytes(freed)}。",
                "清理完成",
                MessageBoxButton.OK,
                MessageBoxImage.Information
            );
        }

        DialogResult = true;
        Close();
    }

    private void CloseBtn_Click(object sender, RoutedEventArgs e)
    {
        Close();
    }
}
