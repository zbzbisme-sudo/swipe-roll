using System.IO;

namespace SwipeRoll.Win.Models;

public enum PhotoSortOrder
{
    NewestFirst,
    OldestFirst
}

public enum SwipeDecision
{
    Keep,
    PendingDelete
}

public sealed class PhotoItem
{
    public required string FullPath { get; init; }
    public required string FileName { get; init; }
    public required string RelativePath { get; init; }
    public required DateTime CapturedAt { get; init; }
    public required long SizeBytes { get; init; }

    /// <summary>
    /// 用于跨会话识别同一张照片（路径+大小+修改时间）
    /// </summary>
    public string Fingerprint => $"{FullPath.ToLowerInvariant()}|{SizeBytes}|{CapturedAt.Ticks}";

    public string FormattedDate => CapturedAt.ToString("yyyy年M月d日 · HH:mm");

    public string FormattedSize => FormatBytes(SizeBytes);

    public static string FormatBytes(long bytes)
    {
        if (bytes <= 0) return "0 KB";
        if (bytes < 1024 * 1024) return $"{bytes / 1024.0:0} KB";
        return $"{bytes / (1024.0 * 1024.0):0.0} MB";
    }
}

public sealed record ActionRecord(PhotoItem Photo, SwipeDecision Decision);
