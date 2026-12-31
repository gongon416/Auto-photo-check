import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

enum PhotoLibraryError: LocalizedError {
    case backupAlbumUnavailable
    case backupCopyFailed(String)
    case backupVerificationFailed(expected: Int, verified: Int)
    case restoreCopyFailed(String)
    case restoreVerificationFailed(expected: Int, verified: Int)

    var errorDescription: String? {
        switch self {
        case .backupAlbumUnavailable:
            return "無法建立「Duplicate Backup」相簿。"
        case .backupCopyFailed(let name):
            return "無法備份相片（\(name)），已停止刪除。"
        case .backupVerificationFailed(let expected, let verified):
            return "備份驗證失敗（預期 \(expected) 張，實際 \(verified) 張），未刪除任何原相。"
        case .restoreCopyFailed(let name):
            return "無法還原相片（\(name)），已保留備份副本。"
        case .restoreVerificationFailed(let expected, let verified):
            return "還原驗證失敗（預期 \(expected) 張，實際 \(verified) 張），未移除備份副本。"
        }
    }
}

final class PhotoLibraryService {
    static let backupAlbumName = "Duplicate Backup"
    private let imageManager = PHCachingImageManager()

    func currentAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestReadWriteAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func fetchAlbumOptions() -> [AlbumOption] {
        var result:[AlbumOption]=[]
        let opts=PHFetchOptions(); opts.predicate=NSPredicate(format:"mediaType == %d",PHAssetMediaType.image.rawValue)
        let albums=PHAssetCollection.fetchAssetCollections(with:.album,subtype:.any,options:nil)
        albums.enumerateObjects{collection,_,_ in
            guard let title=collection.localizedTitle?.trimmingCharacters(in:.whitespacesAndNewlines),!title.isEmpty,title != Self.backupAlbumName else{return}
            let count=PHAsset.fetchAssets(in:collection,options:opts).count
            if count>0{result.append(AlbumOption(id:collection.localIdentifier,title:title,count:count))}
        }
        return result.sorted{$0.count>$1.count}
    }
    func totalPhotoCount()->Int{
        let opts=PHFetchOptions(); opts.predicate=NSPredicate(format:"mediaType == %d",PHAssetMediaType.image.rawValue)
        return PHAsset.fetchAssets(with:.image,options:opts).count
    }
    private func ids(inAlbumsMatching needle:String)->Set<String>{
        var ids=Set<String>()
        let albums=PHAssetCollection.fetchAssetCollections(with:.album,subtype:.any,options:nil)
        albums.enumerateObjects{collection,_,_ in
            guard let title=collection.localizedTitle?.lowercased(),title.contains(needle) else{return}
            PHAsset.fetchAssets(in:collection,options:nil).enumerateObjects{a,_,_ in ids.insert(a.localIdentifier)}
        }
        return ids
    }
    // Load ONLY the chosen album (nil = all). No filename lookup.
    func fetchItems(albumID:String?)->[LibraryPhotoItem]{
        var albumTitle=""
        var fetched:PHFetchResult<PHAsset>
        let opts=PHFetchOptions(); opts.predicate=NSPredicate(format:"mediaType == %d",PHAssetMediaType.image.rawValue)
        opts.sortDescriptors=[NSSortDescriptor(key:"creationDate",ascending:false)]
        if let albumID,let col=PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:[albumID],options:nil).firstObject{
            albumTitle=col.localizedTitle?.lowercased() ?? ""
            fetched=PHAsset.fetchAssets(in:col,options:opts)
        }else{
            fetched=PHAsset.fetchAssets(with:.image,options:opts)
        }
        let isAll = albumID==nil
        let waIDs=isAll ? ids(inAlbumsMatching:"whatsapp") : []
        let sigIDs=isAll ? ids(inAlbumsMatching:"signal") : []
        let dlIDs=isAll ? (ids(inAlbumsMatching:"download").union(ids(inAlbumsMatching:"下載"))) : []
        let backupIDs=isAll ? ids(inAlbumsMatching:Self.backupAlbumName.lowercased()) : []
        let cal=Calendar.current; var items:[LibraryPhotoItem]=[]; items.reserveCapacity(fetched.count)
        fetched.enumerateObjects{asset,_,_ in
            let id=asset.localIdentifier
            if backupIDs.contains(id){return}
            var y=0,m=0
            if let d=asset.creationDate{let c=cal.dateComponents([.year,.month],from:d);y=c.year ?? 0;m=c.month ?? 0}
            let source:DetectedSource
            if asset.mediaSubtypes.contains(.photoScreenshot)||albumTitle.contains("screenshot")||albumTitle.contains("截圖"){source = .screenshot}
            else if albumTitle.contains("whatsapp")||waIDs.contains(id){source = .whatsapp}
            else if albumTitle.contains("signal")||sigIDs.contains(id){source = .signal}
            else if albumTitle.contains("download")||albumTitle.contains("下載")||dlIDs.contains(id){source = .download}
            else{source = .camera}
            items.append(LibraryPhotoItem(id:id,asset:asset,year:y,month:m,creationDate:asset.creationDate,modificationDate:asset.modificationDate,pixelWidth:asset.pixelWidth,pixelHeight:asset.pixelHeight,source:source,filename:"",albumIDs:albumID.map{[$0]} ?? []))
        }
        return items
    }
    func fetchItems(ids:[String])->[LibraryPhotoItem]{
        let fetched=PHAsset.fetchAssets(withLocalIdentifiers:ids,options:nil)
        let cal=Calendar.current; var items:[LibraryPhotoItem]=[]
        fetched.enumerateObjects{asset,_,_ in
            var y=0,m=0
            if let d=asset.creationDate{let c=cal.dateComponents([.year,.month],from:d);y=c.year ?? 0;m=c.month ?? 0}
            items.append(LibraryPhotoItem(id:asset.localIdentifier,asset:asset,year:y,month:m,creationDate:asset.creationDate,modificationDate:asset.modificationDate,pixelWidth:asset.pixelWidth,pixelHeight:asset.pixelHeight,source:asset.mediaSubtypes.contains(.photoScreenshot) ? .screenshot : .camera,filename:"",albumIDs:[]))
        }
        return items
    }

    static func originalFilename(for asset: PHAsset) -> String {
        let resources = PHAssetResource.assetResources(for: asset)
        if let primary = resources.first(where: { $0.type == .photo || $0.type == .fullSizePhoto }) {
            return primary.originalFilename
        }
        return resources.first?.originalFilename ?? ""
    }

    static func detectSource(
        asset: PHAsset,
        filename: String,
        inWhatsAppAlbum: Bool,
        inSignalAlbum: Bool,
        inScreenshotAlbum: Bool
    ) -> DetectedSource {
        if asset.mediaSubtypes.contains(.photoScreenshot) || inScreenshotAlbum {
            return .screenshot
        }

        let lower = filename.lowercased()
        if inWhatsAppAlbum || matchesRegex(lower, pattern: #"whatsapp|img-\d{8}-wa\d+|ptt-\d{8}-wa\d+|(?:^|[^a-z0-9])wa\d{4,}(?:[^a-z0-9]|$)"#) {
            return .whatsapp
        }
        if inSignalAlbum || matchesRegex(lower, pattern: #"signal[-_\s]?\d|signal[-_]?image|signal[-_]?photo|(?:^|[^a-z0-9])signal(?:[^a-z0-9]|$)"#) {
            return .signal
        }
        if matchesRegex(lower, pattern: #"screenshot|screen[-_\s]?shot|screencap|screen[-_\s]?cap|螢幕截圖|截圖|屏幕截图"#) {
            return .screenshot
        }
        return .camera
    }

    private static func matchesRegex(_ text: String, pattern: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Image Data Fetching

    func fetchImageData(for asset: PHAsset, version: PHImageRequestOptionsVersion = .current) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = version
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            let lock = NSLock()
            var resumed = false

            imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if isDegraded { return }

                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: data)
            }
        }
    }

    func loadThumbnail(for asset: PHAsset, targetSize: CGSize, completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, _ in
            completion(image)
        }
    }

    func cancelThumbnailRequest(_ id: PHImageRequestID) {
        if id != PHInvalidImageRequestID {
            imageManager.cancelImageRequest(id)
        }
    }

    // MARK: - Real Asset Copy Creation (Lossless Resource First, UIImage Fallback)

    private func writePrimaryResourceToTempFile(for asset: PHAsset) async -> (url: URL, filename: String)? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first(where: { $0.type == .photo }) ??
                resources.first(where: { $0.type == .fullSizePhoto }) ??
                resources.first(where: { $0.type == .alternatePhoto }) else {
            return nil
        }

        let originalName = resource.originalFilename
        let ext: String
        let pathExt = (originalName as NSString).pathExtension
        if !pathExt.isEmpty {
            ext = pathExt
        } else if let utiExt = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension {
            ext = utiExt
        } else {
            ext = "jpg"
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("apc_copy_\(UUID().uuidString)")
            .appendingPathExtension(ext)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true

        let success: Bool = await withCheckedContinuation { continuation in
            let lock = NSLock()
            var resumed = false
            PHAssetResourceManager.default().writeData(for: resource, toFile: tempURL, options: options) { error in
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: error == nil)
            }
        }

        guard success, FileManager.default.fileExists(atPath: tempURL.path) else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }

        return (tempURL, originalName)
    }

    private func createRealCopy(of original: PHAsset, addToAlbum album: PHAssetCollection?) async throws -> String {
        let displayName = Self.originalFilename(for: original)
        let labelName = displayName.isEmpty ? "photo" : displayName

        // Prefer lossless resource copy (preserves HEIC/JPEG/PNG bytes & original filename)
        if let temp = await writePrimaryResourceToTempFile(for: original) {
            defer { try? FileManager.default.removeItem(at: temp.url) }

            var createdID: String?
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    let resOptions = PHAssetResourceCreationOptions()
                    resOptions.shouldMoveFile = false
                    resOptions.originalFilename = temp.filename.isEmpty ? nil : temp.filename
                    request.addResource(with: .photo, fileURL: temp.url, options: resOptions)
                    request.creationDate = original.creationDate
                    request.location = original.location

                    if let placeholder = request.placeholderForCreatedAsset {
                        createdID = placeholder.localIdentifier
                        if let album = album, let albumChange = PHAssetCollectionChangeRequest(for: album) {
                            albumChange.addAssets([placeholder] as NSArray)
                        }
                    }
                }
                if let id = createdID {
                    return id
                }
            } catch {
                // Fall through to UIImage copy fallback below
            }
        }

        // Fallback: fetch full image data and create a brand-new asset from UIImage
        var data = await fetchImageData(for: original, version: .original)
        if data == nil {
            data = await fetchImageData(for: original, version: .current)
        }
        guard let imageData = data, let uiImage = UIImage(data: imageData) else {
            throw PhotoLibraryError.backupCopyFailed(labelName)
        }

        var fallbackID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetChangeRequest.creationRequestForAsset(from: uiImage)
            request.creationDate = original.creationDate
            request.location = original.location
            if let placeholder = request.placeholderForCreatedAsset {
                fallbackID = placeholder.localIdentifier
                if let album = album, let albumChange = PHAssetCollectionChangeRequest(for: album) {
                    albumChange.addAssets([placeholder] as NSArray)
                }
            }
        }

        guard let finalID = fallbackID else {
            throw PhotoLibraryError.backupCopyFailed(labelName)
        }
        return finalID
    }

    // MARK: - Backup (Real Copy + Verify) -> Then Delete Originals


    // MARK: - Backup folder support
    func exportOriginal(asset: PHAsset, to destination: URL) async -> Bool {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first(where: { $0.type == .photo }) ??
                resources.first(where: { $0.type == .fullSizePhoto }) ??
                resources.first(where: { $0.type == .alternatePhoto }) else { return false }
        let options = PHAssetResourceRequestOptions(); options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().writeData(for: resource, toFile: destination, options: options) { error in
                continuation.resume(returning: error == nil && FileManager.default.fileExists(atPath: destination.path))
            }
        }
    }
    func importPhoto(fileURL: URL, creationDate: Date?) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: fileURL, options: nil)
            if let creationDate { request.creationDate = creationDate }
        }
    }
    func deleteAssets(_ assets: [PHAsset]) async throws {
        guard !assets.isEmpty else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }
    }
}
