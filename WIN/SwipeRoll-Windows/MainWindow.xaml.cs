using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using SwipeRoll.Win.Models;
using SwipeRoll.Win.Services;
using SwipeRoll.Win.Views;

namespace SwipeRoll.Win;

public partial class MainWindow : Window
{
    private readonly PhotoLibraryService _service = new();

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    public MainWindow()
    {
        InitializeComponent();
        SourceInitialized += (_, _) => EnableWindowsDarkTitleBar();
        RefreshView();
    }

    private void EnableWindowsDarkTitleBar()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        int darkMode = 1;
        // DWMWA_USE_IMMERSIVE_DARK_MODE = 20
        _ = DwmSetWindowAttribute(hwnd, 20, ref darkMode, sizeof(int));
    }

    private void OpenFolderBtn_Click(object sender, RoutedEventArgs e)
    {
        using var dialog = new System.Windows.Forms.FolderBrowserDialog
        {
            Description = "选择要快速整理的照片文件夹",
            UseDescriptionForTitle = true,
            ShowNewFolderButton = false
        };

        if (dialog.ShowDialog() == System.Windows.Forms.DialogResult.OK)
        {
            _service.LoadFolder(dialog.SelectedPath);
            FolderPathText.Text = dialog.SelectedPath;
            RefreshView();
        }
    }

    private void SortToggleBtn_Click(object sender, RoutedEventArgs e)
    {
        var next = _service.SortOrder == PhotoSortOrder.NewestFirst
            ? PhotoSortOrder.OldestFirst
            : PhotoSortOrder.NewestFirst;

        _service.SetSortOrder(next);
        SortToggleBtn.Content = next == PhotoSortOrder.NewestFirst ? "最新优先 ↓" : "最早优先 ↑";
        RefreshView();
    }

    private void ReloadBtn_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrEmpty(_service.CurrentFolderPath)) return;

        var result = System.Windows.MessageBox.Show(
            $"确定重新读取当前文件夹的全部照片吗？\n之前静默保留的 {_service.KeptCount} 张照片将重新进入待整理队列。",
            "重新读取全部照片",
            MessageBoxButton.YesNo,
            MessageBoxImage.Question
        );

        if (result == MessageBoxResult.Yes)
        {
            _service.ReloadCurrentFolder();
            RefreshView();
        }
    }

    private void UndoBtn_Click(object sender, RoutedEventArgs e)
    {
        _service.UndoLast();
        RefreshView();
    }

    private void TopTrashZone_Click(object sender, MouseButtonEventArgs e) => HandleDeleteCurrent();

    private void BottomLibraryZone_Click(object sender, MouseButtonEventArgs e) => HandleKeepCurrent();

    private void ReviewDeleteBtn_Click(object sender, RoutedEventArgs e) => OpenDeleteReviewModal();

    private void Window_PreviewKeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Up)
        {
            e.Handled = true;
            HandleDeleteCurrent();
        }
        else if (e.Key == Key.Down)
        {
            e.Handled = true;
            HandleKeepCurrent();
        }
        else if (e.Key == Key.Z)
        {
            e.Handled = true;
            _service.UndoLast();
            RefreshView();
        }
        else if (e.Key == Key.Enter && _service.PendingDelete.Count > 0)
        {
            e.Handled = true;
            OpenDeleteReviewModal();
        }
    }

    private void HandleDeleteCurrent()
    {
        var current = _service.Queue.FirstOrDefault();
        if (current is null) return;

        FlashOverlay(RedFlashOverlay, TopTrashZone, Color.FromRgb(255, 59, 48));
        _service.MarkPendingDelete(current);
        RefreshView();

        // 若是最后一张且有待删照片，自动弹出缩略图确认窗
        if (_service.Queue.Count == 0 && _service.PendingDelete.Count > 0)
        {
            OpenDeleteReviewModal();
        }
    }

    private void HandleKeepCurrent()
    {
        var current = _service.Queue.FirstOrDefault();
        if (current is null) return;

        FlashOverlay(KeepFlashOverlay, BottomLibraryZone, Color.FromRgb(10, 132, 255));
        _service.MarkKeep(current);
        RefreshView();
    }

    private void OpenDeleteReviewModal()
    {
        if (_service.PendingDelete.Count == 0) return;

        var reviewWindow = new DeleteReviewWindow(_service)
        {
            Owner = this
        };
        reviewWindow.ShowDialog();
        RefreshView();
    }

    private void RefreshView()
    {
        UndoBtn.IsEnabled = _service.History.Count > 0;
        RemainingText.Text = $"待整理 {_service.Queue.Count} 张";
        KeptCountText.Text = $"已静默保留 {_service.KeptCount} 张";

        if (_service.PendingDelete.Count > 0)
        {
            ReviewDeleteBtn.Visibility = Visibility.Visible;
            ReviewDeleteBtn.Content = $"待删 {_service.PendingDelete.Count} 张 · 缩略图确认 ({PhotoItem.FormatBytes(_service.PendingDeleteBytes)})";
        }
        else
        {
            ReviewDeleteBtn.Visibility = Visibility.Collapsed;
        }

        var current = _service.Queue.FirstOrDefault();
        if (current is null)
        {
            MainPhotoImage.Source = null;
            MetadataBar.Visibility = Visibility.Collapsed;
            EmptyStatePanel.Visibility = Visibility.Visible;

            if (!string.IsNullOrEmpty(_service.CurrentFolderPath))
            {
                EmptyTitleText.Text = "当前文件夹已全部整理完成";
                EmptySubtitleText.Text = $"已静默保留 {_service.KeptCount} 张照片（下次打开将自动跳过），待确认删除 {_service.PendingDelete.Count} 张。";
                EmptyReviewBtn.Visibility = _service.PendingDelete.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
            }
            else
            {
                EmptyTitleText.Text = "请选择一个照片文件夹开始整理";
                EmptySubtitleText.Text = "使用键盘 ↑ 键标记删除，↓ 键静默保留。已处理过的照片会自动跳过，删除前会弹出全部待删照片缩略图供最终确认。";
                EmptyReviewBtn.Visibility = Visibility.Collapsed;
            }
            return;
        }

        EmptyStatePanel.Visibility = Visibility.Collapsed;
        MetadataBar.Visibility = Visibility.Visible;
        MainPhotoImage.Source = PhotoLibraryService.LoadBitmapUnlocked(current.FullPath, 1920);
        PhotoDateText.Text = current.FormattedDate;
        PhotoDetailText.Text = $"{current.RelativePath} · {current.FormattedSize}";
        PhotoFileNameText.Text = current.FileName;
    }

    private static void FlashOverlay(UIElement overlay, System.Windows.Controls.Border zone, Color accentColor)
    {
        var anim = new DoubleAnimation
        {
            From = 0.85,
            To = 0,
            Duration = TimeSpan.FromMilliseconds(240),
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
        };
        overlay.BeginAnimation(OpacityProperty, anim);

        var brush = new SolidColorBrush(accentColor);
        zone.BorderBrush = brush;
        var timer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromMilliseconds(260)
        };
        timer.Tick += (_, _) =>
        {
            zone.BorderBrush = new SolidColorBrush(Color.FromRgb(42, 42, 52));
            timer.Stop();
        };
        timer.Start();
    }
}
