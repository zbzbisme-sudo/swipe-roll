import SwiftUI
import Photos

struct PHAssetImageView: View {
    @EnvironmentObject private var store: SwipePhotoStore
    let asset: PHAsset
    var targetSize: CGSize = CGSize(width: 1080, height: 1440)

    @State private var uiImage: UIImage?
    @State private var loadedAssetId: String?
    @State private var activeRequestId: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack {
            Color(white: 0.1)

            if let uiImage, loadedAssetId == asset.localIdentifier {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ProgressView()
                    .tint(.white.opacity(0.6))
            }
        }
        .clipped()
        .task(id: asset.localIdentifier) {
            let targetId = asset.localIdentifier
            if loadedAssetId != targetId {
                uiImage = nil
                loadedAssetId = nil
            }
            store.cancelImageRequest(activeRequestId)

            let reqId = store.requestImage(for: asset, targetSize: targetSize) { image in
                guard let image else { return }
                DispatchQueue.main.async {
                    guard asset.localIdentifier == targetId else { return }
                    self.uiImage = image
                    self.loadedAssetId = targetId
                }
            }
            activeRequestId = reqId

            try? await Task.sleep(nanoseconds: 3_600_000_000_000)
            store.cancelImageRequest(reqId)
        }
    }
}
