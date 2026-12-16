# 轻划相册 (SwipeRoll) — 原生 iOS SwiftUI + PhotoKit 工程

## 功能特性
- **上下滑动整理**：上划显示垃圾桶与红色提示并加入待删队列；下滑向底部图库静默标记保留。
- **已阅自动跳过**：下滑保留的照片在本地持久化记录 `PHAsset.localIdentifier`，下次打开不再重复读取。
- **重新读取所有照片**：右上角一键清空已阅记录，重新扫描全部相册照片。
- **按时间正序 / 倒序**：实时切换拍摄时间倒序（最新优先）或正序（最早优先）。
- **最终删除确认**：统一预览全部待删照片、支持单张恢复，确认后调用 `PHPhotoLibrary.shared().performChanges` 向 iOS 系统发出正式删除命令。

---

## 本地导出 .ipa（macOS / Antigravity）

### 方式一：命令行一键打包未签名 `.ipa`（适用于自签 / AltStore / Sideloadly / 巨魔）
```bash
chmod +x scripts/build_ipa.sh
./scripts/build_ipa.sh
```
完成后在 `dist/SwipeRoll.ipa` 获取安装包。

### 方式二：用 Xcode 打开并签名真机安装 / 导出 IPA
```bash
brew install xcodegen
xcodegen generate
open SwipeRoll.xcodeproj
```
1. 在 Xcode 中选中 **SwipeRoll** Target → **Signing & Capabilities**，选择你的 Apple Team。
2. 连接 iPhone 点击 **Run** 直接安装，或选择 **Product → Archive → Distribute App** 导出已签名的 `.ipa`。

### 方式三：无 Mac 时使用 GitHub Actions 自动构建
将本压缩包解压上传到 GitHub 仓库后，在 **Actions → Build Unsigned iOS IPA** 点击 **Run workflow**，等待约 2 分钟即可下载 `SwipeRoll.ipa`。
