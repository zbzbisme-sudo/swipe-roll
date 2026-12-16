using System.IO;
using System.Text.Json;
using System.Windows.Media.Imaging;
using Microsoft.VisualBasic.FileIO;
using SwipeRoll.Win.Models;

namespace SwipeRoll.Win.Services;

public sealed class PhotoLibraryService
{
    private static readonly HashSet<string> SupportedExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif", ".tif", ".tiff"
    };

    private readonly string _stateFilePath;
    private HashSet<string> _keptFingerprints = new(StringComparer.OrdinalIgnoreCase);

    public string? CurrentFolderPath { get; private set; }
    public PhotoSortOrder SortOrder { get; set; } = PhotoSortOrder.NewestFirst;

    public List<PhotoItem> AllPhotos { get; private set; } = new();
    public List<PhotoItem> Queue { get; private set; } = new();
    public List<PhotoItem> PendingDelete { get; private set; } = new();
    public Stack<ActionRecord> History { get; } = new();

    public int KeptCount => AllPhotos.Count(p => _keptFingerprints.Contains(p.Fingerprint));
    public long PendingDeleteBytes => PendingDelete.Sum(p => p.SizeBytes);

    public PhotoLibraryService()
    {
        var appDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "SwipeRollWin"
        );
        Directory.CreateDirectory(appDataDir);
        _stateFilePath = Path.Combine(appDataDir, "processed_photos.json");
        LoadPersistedState();
    }

    /// <summary>
    /// 读取指定文件夹（含子目录）中的全部照片，自动跳过已静默保留的照片
    /// </summary>
    public int LoadFolder(string folderPath)
    {
        if (!Directory.Exists(folderPath)) return 0;

        CurrentFolderPath = folderPath;
        PendingDelete.Clear();
        History.Clear();

        var items = new List<PhotoItem>();
        var files = Directory.EnumerateFiles(folderPath, "*.*", System.IO.SearchOption.AllDirectories);

        foreach (var file in files)
        {
            var ext = Path.GetExtension(file);
            if (!SupportedExtensions.Contains(ext)) continue;

            try
            {
                var info = new FileInfo(file);
                if (!info.Exists) continue;

                items.Add(new PhotoItem
                {
                    FullPath = info.FullName,
                    FileName = info.Name,
                    RelativePath = Path.GetRelativePath(folderPath, info.FullName),
                    CapturedAt = info.LastWriteTime,
                    SizeBytes = info.Length
                });
            }
            catch
            {
                // 跳过无权限或被占用的文件
            }
        }

        AllPhotos = items;
        RebuildQueue();
        return AllPhotos.Count;
    }

    public void SetSortOrder(PhotoSortOrder order)
    {
        SortOrder = order;
        RebuildQueue();
    }

    public void RebuildQueue()
    {
        var pendingSet = new HashSet<string>(PendingDelete.Select(p => p.Fingerprint));
        IEnumerable<PhotoItem> filtered = AllPhotos.Where(p =>
            File.Exists(p.FullPath) &&
            !_keptFingerprints.Contains(p.Fingerprint) &&
            !pendingSet.Contains(p.Fingerprint)
        );

        filtered = SortOrder == PhotoSortOrder.NewestFirst
            ? filtered.OrderByDescending(p => p.CapturedAt)
            : filtered.OrderBy(p => p.CapturedAt);

        Queue = filtered.ToList();
    }

    /// <summary>
    /// 方向键 ↓：仅在本地后台记录已处理标记，不再读取显示
    /// </summary>
    public void MarkKeep(PhotoItem photo)
    {
        _keptFingerprints.Add(photo.Fingerprint);
        SavePersistedState();
        Queue.RemoveAll(p => p.Fingerprint == photo.Fingerprint);
        History.Push(new ActionRecord(photo, SwipeDecision.Keep));
    }

    /// <summary>
    /// 方向键 ↑：暂存至待删除队列，最终统一展示缩略图确认
    /// </summary>
    public void MarkPendingDelete(PhotoItem photo)
    {
        if (PendingDelete.All(p => p.Fingerprint != photo.Fingerprint))
        {
            PendingDelete.Add(photo);
        }
        Queue.RemoveAll(p => p.Fingerprint == photo.Fingerprint);
        History.Push(new ActionRecord(photo, SwipeDecision.PendingDelete));
    }

    /// <summary>
    /// 撤销上一步操作
    /// </summary>
    public ActionRecord? UndoLast()
    {
        if (History.Count == 0) return null;
        var last = History.Pop();

        if (last.Decision == SwipeDecision.Keep)
        {
            _keptFingerprints.Remove(last.Photo.Fingerprint);
            SavePersistedState();
        }
        else
        {
            PendingDelete.RemoveAll(p => p.Fingerprint == last.Photo.Fingerprint);
        }

        RebuildQueue();
        return last;
    }

    /// <summary>
    /// 从待删除缩略图弹窗中救回某张照片并静默保留
    /// </summary>
    public void RescueFromPending(PhotoItem photo)
    {
        PendingDelete.RemoveAll(p => p.Fingerprint == photo.Fingerprint);
        _keptFingerprints.Add(photo.Fingerprint);
        SavePersistedState();
    }

    /// <summary>
    /// 重新读取当前文件夹中的全部照片（清空当前文件夹的已阅记录）
    /// </summary>
    public void ReloadCurrentFolder()
    {
        foreach (var photo in AllPhotos)
        {
            _keptFingerprints.Remove(photo.Fingerprint);
        }
        SavePersistedState();
        History.Clear();
        RebuildQueue();
    }

    /// <summary>
    /// 最终确认后，安全移至 Windows 回收站（可从回收站恢复）
    /// </summary>
    public (int DeletedCount, long FreedBytes, List<string> Errors) CommitDeleteToRecycleBin()
    {
        int deleted = 0;
        long freed = 0;
        var errors = new List<string>();
        var remaining = new List<PhotoItem>();

        foreach (var photo in PendingDelete)
        {
            try
            {
                if (File.Exists(photo.FullPath))
                {
                    FileSystem.DeleteFile(
                        photo.FullPath,
                        UIOption.OnlyErrorDialogs,
                        RecycleOption.SendToRecycleBin
                    );
                    deleted++;
                    freed += photo.SizeBytes;
                }
            }
            catch (Exception ex)
            {
                errors.Add($"{photo.FileName}: {ex.Message}");
                remaining.Add(photo);
            }
        }

        var deletedSet = new HashSet<string>(
            PendingDelete.Except(remaining).Select(p => p.Fingerprint)
        );
        AllPhotos.RemoveAll(p => deletedSet.Contains(p.Fingerprint));
        PendingDelete = remaining;
        History.Clear();
        RebuildQueue();

        return (deleted, freed, errors);
    }

    /// <summary>
    /// 高效异步解码图片（支持自动释放文件锁，防止删除时提示文件占用）
    /// </summary>
    public static BitmapImage? LoadBitmapUnlocked(string filePath, int decodePixelWidth = 1600)
    {
        if (!File.Exists(filePath)) return null;
        try
        {
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.DecodePixelWidth = decodePixelWidth;
            bmp.UriSource = new Uri(filePath, UriKind.Absolute);
            bmp.EndInit();
            bmp.Freeze();
            return bmp;
        }
        catch
        {
            return null;
        }
    }

    private void LoadPersistedState()
    {
        try
        {
            if (!File.Exists(_stateFilePath)) return;
            var json = File.ReadAllText(_stateFilePath);
            var list = JsonSerializer.Deserialize<List<string>>(json);
            if (list != null)
            {
                _keptFingerprints = new HashSet<string>(list, StringComparer.OrdinalIgnoreCase);
            }
        }
        catch
        {
            _keptFingerprints = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        }
    }

    private void SavePersistedState()
    {
        try
        {
            var json = JsonSerializer.Serialize(_keptFingerprints.ToList());
            File.WriteAllText(_stateFilePath, json);
        }
        catch
        {
            // Ignore IO errors gracefully
        }
    }
}
