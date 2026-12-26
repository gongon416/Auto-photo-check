import SwiftUI
import Photos

struct AssetThumbnailView: View {
    let asset: PHAsset
    let service: PhotoLibraryService
    var targetSize: CGSize = CGSize(width: 360, height: 360)

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack {
            Color(uiColor: .systemGray5)
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ProgressView()
                    .tint(.secondary)
            }
        }
        .clipped()
        .onAppear {
            loadImage()
        }
        .onDisappear {
            service.cancelThumbnailRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
        .onChange(of: asset.localIdentifier) { _, _ in
            service.cancelThumbnailRequest(requestID)
            image = nil
            loadImage()
        }
    }

    private func loadImage() {
        let reqAssetID = asset.localIdentifier
        requestID = service.loadThumbnail(for: asset, targetSize: targetSize) { img in
            DispatchQueue.main.async {
                if asset.localIdentifier == reqAssetID, let img = img {
                    self.image = img
                }
            }
        }
    }
}
