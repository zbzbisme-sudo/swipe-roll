import SwiftUI
import Photos

struct DeleteReviewSheet: View {
    @EnvironmentObject private var store: SwipePhotoStore
    @Environment(\.dismiss) private var dismiss
    @State private var isDeleting = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.pendingDelete.isEmpty {
                    ContentUnavailableView(
                        "待删除队列为空",
                        systemImage: "trash.slash",
                        description: Text("所有标记删除的照片已移出或清理完成。")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("点击任意照片右上角的“保留”可将其移出待删列表，避免误删。")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(store.pendingDelete, id: \.localIdentifier) { asset in
                                    ZStack(alignment: .topTrailing) {
                                        PHAssetImageView(
                                            asset: asset,
                                            targetSize: CGSize(width: 360, height: 480)
                                        )
                                        .aspectRatio(3 / 4, contentMode: .fill)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                                        Button {
                                            store.rescueFromPending(asset)
                                        } label: {
                                            Text("保留")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 5)
                                                .background(Capsule().fill(Color.black.opacity(0.72)))
                                        }
                                        .padding(6)
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }

                // 底部固定删除按钮 -> 触发真实 iOS 系统级删除确认弹窗
                VStack(spacing: 8) {
                    Text("共 \(store.pendingDelete.count) 张待删 · 预计释放 \(SwipePhotoStore.formatBytes(store.pendingDeleteTotalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button {
                        Task {
                            isDeleting = true
                            let success = await store.commitSystemDeletion()
                            isDeleting = false
                            if success {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isDeleting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "trash.fill")
                            }
                            Text("向 iOS 发出删除命令 (\(store.pendingDelete.count))")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(store.pendingDelete.isEmpty ? Color.gray.opacity(0.4) : Color.red)
                        )
                    }
                    .disabled(store.pendingDelete.isEmpty || isDeleting)
                }
                .padding(16)
                .background(Color(white: 0.08))
            }
            .background(Color(white: 0.06))
            .navigationTitle("确认删除照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
