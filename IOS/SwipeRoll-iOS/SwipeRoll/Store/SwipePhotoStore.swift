import Foundation
import Photos
import SwiftUI

@MainActor
final class SwipePhotoStore: ObservableObject {
    @Published var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var sortOrder: PhotoSortOrder {
        didSet {
            UserDefaults.standard.set(sortOrder.rawValue, forKey: Keys.sortOrder)
            fetchUnprocessedPhotos()
        }
    }

    @Published private(set) var queue: [PHAsset] = []
    @Published private(set) var pendingDelete: [PHAsset] = []
    @Published private(set) var keptCount: Int = 0
    @Published private(set) var history: [SwipeHistoryItem] = []
    @Published private(set) var totalFreedBytes: Int64 = 0
    @Published var toastMessage: String?

    private let imageManager = PHCachingImageManager()
    private var sizeCache: [String: Int64] = [:]
    private var processedIdsCache: Set<String>
    private var saveProcessedTask: Task<Void, Never>?
    private var preheatedIds: [String] = []

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 · HH:mm"
        return formatter
    }()

    private enum Keys {
        static let processedIds = "com.swiperoll.ios.processedAssetIds"
        static let sortOrder = "com.swiperoll.ios.sortOrder"
        static let totalFreedBytes = "com.swiperoll.ios.totalFreedBytes"
    }

    private var processedIds: Set<String> {
        get { processedIdsCache }
        set {
            processedIdsCache = newValue
            keptCount = newValue.count
            scheduleSaveProcessedIds()
        }
    }

    init() {
        let savedSort = UserDefaults.standard.string(forKey: Keys.sortOrder)
        self.sortOrder = PhotoSortOrder(rawValue: savedSort ?? "") ?? .newestFirst
        self.totalFreedBytes = Int64(UserDefaults.standard.integer(forKey: Keys.totalFreedBytes))
        let initialProcessed = Set(UserDefaults.standard.stringArray(forKey: Keys.processedIds) ?? [])
        self.processedIdsCache = initialProcessed
        self.keptCount = initialProcessed.count
    }

    var canUndo: Bool {
        !history.isEmpty
    }

    var pendingDeleteTotalBytes: Int64 {
        pendingDelete.reduce(0) { $0 + estimatedFileSize(for: $1) }
    }

    // MARK: - Authorization

    func requestAccessAndLoad() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        if status == .authorized || status == .limited {
            fetchUnprocessedPhotos()
        }
    }

    // MARK: - Fetch Photos (Skips Processed IDs)

    func fetchUnprocessedPhotos() {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else {
            return
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: sortOrder.isAscending)
        ]

        let result = PHAsset.fetchAssets(with: options)
        let skipped = processedIds
        let pendingIds = Set(pendingDelete.map(\.localIdentifier))

        var fetched: [PHAsset] = []
        var seenIds = Set<String>()
        fetched.reserveCapacity(result.count)

        result.enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier
            if !skipped.contains(id) && !pendingIds.contains(id) && seenIds.insert(id).inserted {
                fetched.append(asset)
            }
        }

        self.queue = fetched
        self.keptCount = skipped.count
        updatePreheatWindow()
    }

    // MARK: - Swipe Actions

    /// 下滑：仅在后台静默标记 localIdentifier，后续不再读取显示
    func keepSilently(_ asset: PHAsset) {
        processedIdsCache.insert(asset.localIdentifier)
        keptCount = processedIdsCache.count
        scheduleSaveProcessedIds()

        removeFromQueue(asset)
        pendingDelete.removeAll { $0.localIdentifier == asset.localIdentifier }
        history.append(SwipeHistoryItem(asset: asset, decision: .keep))
        updatePreheatWindow()
    }

    /// 上划：暂存到待删除队列，最终统一确认后再向 iOS 发出删除命令
    func stageForDeletion(_ asset: PHAsset) {
        if !pendingDelete.contains(where: { $0.localIdentifier == asset.localIdentifier }) {
            pendingDelete.append(asset)
        }
        removeFromQueue(asset)
        history.append(SwipeHistoryItem(asset: asset, decision: .pendingDelete))
        updatePreheatWindow()
    }

    /// 撤销上一步滑动
    func undoLastAction() {
        guard let last = history.popLast() else { return }
        switch last.decision {
        case .keep:
            processedIdsCache.remove(last.asset.localIdentifier)
            keptCount = processedIdsCache.count
            scheduleSaveProcessedIds()
            showToast("已撤销保留标记")
        case .pendingDelete:
            pendingDelete.removeAll { $0.localIdentifier == last.asset.localIdentifier }
            showToast("已撤销移入待删")
        }
        if !queue.contains(where: { $0.localIdentifier == last.asset.localIdentifier }) {
            queue.insert(last.asset, at: 0)
        }
        updatePreheatWindow()
    }

    /// 在最终确认页将误划照片移出待删，转为静默保留
    func rescueFromPending(_ asset: PHAsset) {
        pendingDelete.removeAll { $0.localIdentifier == asset.localIdentifier }
        history.removeAll { $0.asset.localIdentifier == asset.localIdentifier }
        var ids = processedIds
        ids.insert(asset.localIdentifier)
        processedIds = ids
        showToast("已移出待删并静默保留")
    }

    // MARK: - Final Batch Delete Command to iOS PhotoKit

    func commitSystemDeletion() async -> Bool {
        let targets = pendingDelete
        guard !targets.isEmpty else { return false }

        let estimatedBytes = pendingDeleteTotalBytes
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(targets as NSArray)
            }
            let deletedIds = Set(targets.map(\.localIdentifier))
            pendingDelete.removeAll()
            history.removeAll { deletedIds.contains($0.asset.localIdentifier) }

            totalFreedBytes += estimatedBytes
            UserDefaults.standard.set(Int(totalFreedBytes), forKey: Keys.totalFreedBytes)

            showToast("已删除 \(targets.count) 张照片 · 释放 \(Self.formatBytes(estimatedBytes))")
            return true
        } catch {
            // 用户在系统弹窗点击了“不允许”或权限受限
            showToast("已取消系统删除")
            return false
        }
    }

    // MARK: - Reload All Processed Photos

    func reloadAllPhotos() {
        processedIds = []
        flushProcessedIds()
        history.removeAll { $0.decision == .keep }
        fetchUnprocessedPhotos()
        showToast("已清空已阅记录，重新读取全部照片")
    }

    func flushProcessedIds() {
        saveProcessedTask?.cancel()
        saveProcessedTask = nil
        UserDefaults.standard.set(Array(processedIdsCache), forKey: Keys.processedIds)
    }

    // MARK: - Helpers

    private func scheduleSaveProcessedIds() {
        saveProcessedTask?.cancel()
        saveProcessedTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            UserDefaults.standard.set(Array(self.processedIdsCache), forKey: Keys.processedIds)
        }
    }

    private func removeFromQueue(_ asset: PHAsset) {
        if queue.first?.localIdentifier == asset.localIdentifier {
            queue.removeFirst()
        } else {
            queue.removeAll { $0.localIdentifier == asset.localIdentifier }
        }
    }

    private func updatePreheatWindow() {
        let upcoming = Array(queue.prefix(6))
        let upcomingIds = upcoming.map(\.localIdentifier)
        guard upcomingIds != preheatedIds else { return }

        preheatedIds = upcomingIds
        imageManager.stopCachingImagesForAllAssets()
        guard !upcoming.isEmpty else { return }

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        imageManager.startCachingImages(
            for: upcoming,
            targetSize: CGSize(width: 1080, height: 1440),
            contentMode: .aspectFill,
            options: options
        )
    }

    func estimatedFileSize(for asset: PHAsset) -> Int64 {
        if let cached = sizeCache[asset.localIdentifier] {
            return cached
        }
        let resources = PHAssetResource.assetResources(for: asset)
        if let first = resources.first,
           let unsignedSize = first.value(forKey: "fileSize") as? CLong {
            let bytes = Int64(unsignedSize)
            sizeCache[asset.localIdentifier] = bytes
            return bytes
        }
        let fallback: Int64 = 2_500_000
        sizeCache[asset.localIdentifier] = fallback
        return fallback
    }

    @discardableResult
    func requestImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFill,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        return imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        ) { image, _ in
            completion(image)
        }
    }

    func cancelImageRequest(_ requestID: PHImageRequestID) {
        guard requestID != PHInvalidImageRequestID else { return }
        imageManager.cancelImageRequest(requestID)
    }

    func showToast(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if toastMessage == message {
                withAnimation(.easeIn(duration: 0.2)) {
                    toastMessage = nil
                }
            }
        }
    }

    static func formatBytes(_ bytes: Int64) -> String {
        byteFormatter.string(fromByteCount: bytes)
    }

    static func formatDate(_ date: Date?) -> String {
        guard let date else { return "未知日期" }
        return dateFormatter.string(from: date)
    }
}
