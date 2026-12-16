import SwiftUI
import Photos
import UIKit

struct SwipeDeckView: View {
    @EnvironmentObject private var store: SwipePhotoStore
    let onOpenDeleteReview: () -> Void
    let onRequestReload: () -> Void

    @State private var dragOffsetY: CGFloat = 0
    @State private var cleanPreview: Bool = false
    @State private var isAnimatingExit: Bool = false
    @State private var crossedThreshold: Bool = false

    private let commitThreshold: CGFloat = 105
    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)

    private var currentAsset: PHAsset? { store.queue.first }
    private var nextAsset: PHAsset? { store.queue.dropFirst().first }

    private var upProgress: CGFloat {
        min(max(-dragOffsetY / commitThreshold, 0), 1)
    }

    private var downProgress: CGFloat {
        min(max(dragOffsetY / commitThreshold, 0), 1)
    }

    var body: some View {
        ZStack {
            // 上划红色氛围提示
            VStack {
                LinearGradient(
                    colors: [Color.red.opacity(0.35 * upProgress), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 180)
                Spacer()
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 下滑蓝色保留氛围提示
            VStack {
                Spacer()
                LinearGradient(
                    colors: [.clear, Color.blue.opacity(0.28 * downProgress)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 180)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 14) {
                topTrashBar
                centerPhotoArea
                bottomLibraryBar
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Top Trash Zone

    private var topTrashBar: some View {
        HStack {
            // 左侧：撤销或剩余张数
            Group {
                if store.canUndo {
                    Button {
                        impactLight.impactOccurred()
                        store.undoLastAction()
                    } label: {
                        Label("撤销", systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(minHeight: 44)
                            .padding(.horizontal, 10)
                    }
                } else {
                    Text("余 \(store.queue.count) 张")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44, alignment: .leading)
                        .padding(.leading, 4)
                }
            }
            .frame(width: 84, alignment: .leading)

            Spacer()

            // 中央：上划删除垃圾桶目标区
            Button {
                if let asset = currentAsset {
                    commitSwipe(.pendingDelete, for: asset)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: upProgress >= 1 ? "trash.fill" : "trash")
                        .font(.subheadline.weight(.semibold))
                    Text(upProgress >= 1 ? "松手移入待删" : (upProgress > 0.15 ? "继续上划删除" : "上划删除"))
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(upProgress >= 1 ? .white : (upProgress > 0.15 ? Color.red : Color.white.opacity(0.85)))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            upProgress >= 1
                                ? Color.red
                                : (upProgress > 0.15 ? Color.red.opacity(0.22) : Color(white: 0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(upProgress > 0.15 ? Color.red.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                        )
                )
                .scaleEffect(1 + 0.1 * upProgress)
            }
            .disabled(currentAsset == nil || isAnimatingExit)

            Spacer()

            // 右侧：待删除确认入口
            Group {
                if !store.pendingDelete.isEmpty {
                    Button(action: onOpenDeleteReview) {
                        Text("待删 \(store.pendingDelete.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.38))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.red.opacity(0.16))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.red.opacity(0.35), lineWidth: 1)
                                    )
                            )
                    }
                } else {
                    Button {
                        cleanPreview.toggle()
                    } label: {
                        Image(systemName: cleanPreview ? "eye" : "eye.slash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                }
            }
            .frame(width: 84, alignment: .trailing)
        }
    }

    // MARK: - Center Photo Card Stack

    private var centerPhotoArea: some View {
        GeometryReader { geo in
            ZStack {
                if let asset = currentAsset {
                    if let next = nextAsset {
                        PHAssetImageView(asset: next)
                            .id(next.localIdentifier)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .overlay(Color.black.opacity(0.35))
                            .scaleEffect(0.94 + 0.06 * max(upProgress, downProgress))
                            .opacity(0.45 + 0.45 * max(upProgress, downProgress))
                            .allowsHitTesting(false)
                    }

                    activeCard(for: asset, size: geo.size)
                        .id(asset.localIdentifier)
                } else {
                    completedView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func activeCard(for asset: PHAsset, size: CGSize) -> some View {
        ZStack {
            PHAssetImageView(asset: asset)
                .frame(width: size.width, height: size.height)

            // 上划红色警示遮罩
            if upProgress > 0.05 {
                LinearGradient(
                    colors: [Color.red.opacity(0.68), Color.red.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(upProgress)

                VStack(spacing: 10) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Circle().fill(Color.red))
                        .shadow(color: .red.opacity(0.45), radius: 18)

                    Text(upProgress >= 1 ? "松手移入待删" : "上划标记删除")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text("将在最后统一确认后向 iOS 发送删除指令")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .opacity(upProgress)
                .scaleEffect(0.88 + 0.14 * upProgress)
            }

            // 下滑蓝色静默保留遮罩
            if downProgress > 0.05 {
                LinearGradient(
                    colors: [.clear, Color.blue.opacity(0.48)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(downProgress)

                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Circle().fill(Color.blue))
                        .shadow(color: .blue.opacity(0.45), radius: 18)

                    Text(downProgress >= 1 ? "松手保留到相册" : "下滑保留")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text("仅后台静默标记，后续不再重复读取")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .opacity(downProgress)
                .scaleEffect(0.88 + 0.14 * downProgress)
            }

            // 底部照片元信息（无药丸背景，仅测量对比度渐变遮罩）
            if !cleanPreview {
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(SwipePhotoStore.formatDate(asset.creationDate))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                            Text("\(SwipePhotoStore.formatBytes(store.estimatedFileSize(for: asset))) · \(asset.pixelWidth)×\(asset.pixelHeight)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                    .padding(.top, 52)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.82)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    upProgress >= 1
                        ? Color.red
                        : (downProgress >= 1 ? Color.blue : Color.white.opacity(0.1)),
                    lineWidth: (upProgress >= 1 || downProgress >= 1) ? 2 : 1
                )
        )
        .shadow(color: .black.opacity(0.6), radius: 22, y: 10)
        .offset(y: dragOffsetY)
        .scaleEffect(1 - min(abs(dragOffsetY) / 1600, 0.1))
        .rotationEffect(.degrees(Double(dragOffsetY / 110)))
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.16)) {
                cleanPreview.toggle()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard !isAnimatingExit else { return }
                    dragOffsetY = value.translation.height
                    let isOver = abs(dragOffsetY) >= commitThreshold
                    if isOver != crossedThreshold {
                        crossedThreshold = isOver
                        if isOver {
                            impactMedium.impactOccurred()
                        }
                    }
                }
                .onEnded { value in
                    guard !isAnimatingExit else { return }
                    let predicted = value.predictedEndTranslation.height
                    if value.translation.height <= -commitThreshold || predicted <= -260 {
                        commitSwipe(.pendingDelete, for: asset)
                    } else if value.translation.height >= commitThreshold || predicted >= 260 {
                        commitSwipe(.keep, for: asset)
                    } else {
                        crossedThreshold = false
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                            dragOffsetY = 0
                        }
                    }
                }
        )
    }

    private func commitSwipe(_ decision: SwipeDecision, for asset: PHAsset) {
        guard !isAnimatingExit else { return }
        isAnimatingExit = true
        crossedThreshold = false
        impactLight.impactOccurred()

        let exitY: CGFloat = decision == .pendingDelete ? -700 : 700
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            dragOffsetY = exitY
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if decision == .pendingDelete {
                    store.stageForDeletion(asset)
                } else {
                    store.keepSilently(asset)
                }
                dragOffsetY = 0
                isAnimatingExit = false
            }
        }
    }

    // MARK: - Bottom Library Zone

    private var bottomLibraryBar: some View {
        Button {
            if let asset = currentAsset {
                commitSwipe(.keep, for: asset)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 19, weight: .medium))

                VStack(alignment: .leading, spacing: 2) {
                    Text(downProgress >= 1 ? "松手保留到相册" : "下滑保留到个人相册")
                        .font(.caption.weight(.semibold))
                    Text("仅后台标记 · 此照片不再显示")
                        .font(.caption2)
                        .foregroundStyle(downProgress >= 1 ? .white.opacity(0.85) : .secondary)
                }
            }
            .foregroundStyle(downProgress >= 1 ? .white : Color.white.opacity(0.9))
            .padding(.horizontal, 20)
            .frame(minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(downProgress >= 1 ? Color.blue : (downProgress > 0.15 ? Color.blue.opacity(0.22) : Color(white: 0.14)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(downProgress > 0.15 ? Color.blue.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1)
                    )
            )
            .scaleEffect(1 + 0.08 * downProgress)
        }
        .disabled(currentAsset == nil || isAnimatingExit)
    }

    // MARK: - Completed Empty State

    private var completedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.blue)

            Text("当前队列已整理完毕")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)

            Text("已静默保留 \(store.keptCount) 张照片，下次打开将自动跳过不再读取。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !store.pendingDelete.isEmpty {
                Button(action: onOpenDeleteReview) {
                    Text("预览并确认删除 (\(store.pendingDelete.count) 张 · \(SwipePhotoStore.formatBytes(store.pendingDeleteTotalBytes)))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.red))
                }
                .padding(.top, 4)
            }

            Button(action: onRequestReload) {
                Label("重新读取所有照片", systemImage: "arrow.counterclockwise")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.18)))
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(white: 0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }
}
