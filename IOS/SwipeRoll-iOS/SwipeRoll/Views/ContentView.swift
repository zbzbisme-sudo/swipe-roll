import SwiftUI
import Photos

struct ContentView: View {
    @EnvironmentObject private var store: SwipePhotoStore
    @State private var showDeleteReview = false
    @State private var showReloadConfirm = false

    var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.035, green: 0.035, blue: 0.043)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                Divider()
                    .overlay(Color.white.opacity(0.08))

                switch store.authorizationStatus {
                case .authorized, .limited:
                    SwipeDeckView(
                        onOpenDeleteReview: { showDeleteReview = true },
                        onRequestReload: { showReloadConfirm = true }
                    )
                case .notDetermined:
                    permissionPrompt
                default:
                    deniedView
                }
            }

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(white: 0.16).opacity(0.95))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                            )
                    )
                    .padding(.top, 64)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task {
            if store.authorizationStatus == .authorized || store.authorizationStatus == .limited {
                store.fetchUnprocessedPhotos()
            } else if store.authorizationStatus == .notDetermined {
                await store.requestAccessAndLoad()
            }
        }
        .sheet(isPresented: $showDeleteReview) {
            DeleteReviewSheet()
                .environmentObject(store)
        }
        .confirmationDialog(
            "重新读取所有照片",
            isPresented: $showReloadConfirm,
            titleVisibility: .visible
        ) {
            Button("重新读取全部照片（清空已阅记录）", role: .destructive) {
                store.reloadAllPhotos()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("之前下滑保留并隐藏的 \(store.keptCount) 张照片将重新回到整理队列中。")
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("轻划相册")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)

            Spacer()

            Button {
                store.sortOrder = store.sortOrder.toggled()
                store.showToast(store.sortOrder == .newestFirst ? "已切换为时间倒序（最新优先）" : "已切换为时间正序（最早优先）")
            } label: {
                Label(
                    store.sortOrder.label,
                    systemImage: store.sortOrder == .newestFirst ? "arrow.down.circle" : "arrow.up.circle"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(white: 0.14))
                )
            }

            Button {
                showReloadConfirm = true
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 38, height: 38)
            }
            .accessibilityLabel("重新读取所有照片")
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var permissionPrompt: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "photo.stack")
                .font(.system(size: 46))
                .foregroundStyle(.blue)
            Text("授权访问照片图库")
                .font(.title3.weight(.semibold))
            Text("轻划相册仅在本地整理您的照片，不会上传任何图片。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("允许访问照片") {
                Task { await store.requestAccessAndLoad() }
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
    }

    private var deniedView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.shield")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("未获得相册读取权限")
                .font(.headline)
            Text("请在 iOS“设置 → 轻划相册 → 照片”中开启“完全访问”权限。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("前往系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
    }
}
