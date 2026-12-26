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

    func fetchBackupAlbum() -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", Self.backupAlbumName)
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: options)
        return collections.firstObject
    }

    func ensureBackupAlbum() async throws -> PHAssetCollection {
        if let existing = fetchBackupAlbum() {
            return existing
        }

        var placeholderID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.backupAlbumName)
            placeholderID = request.placeholderForCreatedAssetCollection.localIdentifier
        }

        if let id = placeholderID {
            let fetched = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil)
            if let created = fetched.firstObject {
                return created
            }
        }
        if let fallback = fetchBackupAlbum() {
            return fallback
        }
        throw PhotoLibraryError.backupAlbumUnavailable
    }

    func fetchBackupAssets() -> [BackupItem] {
        guard let album = fetchBackupAlbum() else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let result = PHAsset.fetchAssets(in: album, options: options)
        var items: [BackupItem] = []
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            items.append(BackupItem(id: asset.localIdentifier, asset: asset, creationDate: asset.creationDate))
        }
        return items
    }

    func fetchAllLibraryPhotos() -> [LibraryPhotoItem] {
        // Index album memberships so we can detect WhatsApp / Signal albums and exclude Duplicate Backup
        var backupAssetIDs = Set<String>()
        var whatsappAssetIDs = Set<String>()
        var signalAssetIDs = Set<String>()
        var screenshotAlbumIDs = Set<String>()

        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        userAlbums.enumerateObjects { collection, _, _ in
            guard let title = collection.localizedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { return }
            let lower = title.lowercased()

            let isBackup = (title == Self.backupAlbumName)
            let isWA = lower.contains("whatsapp")
            let isSignal = lower.contains("signal")
            let isScreenshot = lower.contains("screenshot") || title.contains("螢幕截圖") || title.contains("截圖")

            guard isBackup || isWA || isSignal || isScreenshot else { return }
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            assets.enumerateObjects { asset, _, _ in
                let id = asset.localIdentifier
                if isBackup { backupAssetIDs.insert(id) }
                if isWA { whatsappAssetIDs.insert(id) }
                if isSignal { signalAssetIDs.insert(id) }
                if isScreenshot { screenshotAlbumIDs.insert(id) }
            }
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let fetched = PHAsset.fetchAssets(with: .image, options: options)
        let calendar = Calendar.current
        var items: [LibraryPhotoItem] = []
        items.reserveCapacity(fetched.count)

        fetched.enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier
            if backupAssetIDs.contains(id) {
                return
            }

            let date = asset.creationDate
            let year: Int
            let month: Int
            if let date = date {
                let comps = calendar.dateComponents([.year, .month], from: date)
                year = comps.year ?? 0
                month = comps.month ?? 0
            } else {
                year = 0
                month = 0
            }

            // Do NOT call PHAssetResource.assetResources per asset here:
            // on a large library that makes initial load appear stuck at 0.
            let filename = ""
            let source = Self.detectSource(
                asset: asset,
                filename: filename,
                inWhatsAppAlbum: whatsappAssetIDs.contains(id),
                inSignalAlbum: signalAssetIDs.contains(id),
                inScreenshotAlbum: screenshotAlbumIDs.contains(id)
            )

            items.append(LibraryPhotoItem(
                id: id,
                asset: asset,
                year: year,
                month: month,
                creationDate: date,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                source: source,
                filename: filename
            ))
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
        return .other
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

    /// Small thumbnail data for hashing. Avoids downloading full-size / iCloud originals during scan.
    func fetchThumbnailData(for asset: PHAsset, maxPixel: CGFloat = 128) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            let lock = NSLock(); var resumed = false
            imageManager.requestImage(for: asset, targetSize: CGSize(width: maxPixel, height: maxPixel), contentMode: .aspectFit, options: options) { image, info in
                if ((info?[PHImageResultIsDegradedKey] as? Bool) ?? false) { return }
                lock.lock(); defer { lock.unlock() }
                guard !resumed else { return }; resumed = true
                continuation.resume(returning: image?.jpegData(compressionQuality: 0.8))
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

    func backupAndDelete(
        assets: [PHAsset],
        progress: @escaping (Int, Int, String) -> Void
    ) async throws -> Int {
        guard !assets.isEmpty else { return 0 }

        let album = try await ensureBackupAlbum()
        let originalIDs = Set(assets.map(\.localIdentifier))
        var createdCopyIDs: [String] = []
        createdCopyIDs.reserveCapacity(assets.count)

        for (index, asset) in assets.enumerated() {
            progress(index, assets.count, "備份副本中 \(index + 1) / \(assets.count)…")
            let copyID = try await createRealCopy(of: asset, addToAlbum: album)
            createdCopyIDs.append(copyID)
        }

        // Verify EVERY backup copy exists as a DISTINCT asset AND is inside "Duplicate Backup"
        progress(assets.count, assets.count, "驗證備份副本…")
        let distinctCopyIDs = createdCopyIDs.filter { !originalIDs.contains($0) }
        let fetchedCopies = PHAsset.fetchAssets(withLocalIdentifiers: distinctCopyIDs, options: nil)

        var verifiedInAlbumIDs = Set<String>()
        if let refreshedAlbum = fetchBackupAlbum() {
            let albumAssets = PHAsset.fetchAssets(in: refreshedAlbum, options: nil)
            albumAssets.enumerateObjects { a, _, _ in
                verifiedInAlbumIDs.insert(a.localIdentifier)
            }
        }

        let verifiedCount = distinctCopyIDs.filter { verifiedInAlbumIDs.contains($0) }.count
        guard fetchedCopies.count == assets.count, verifiedCount == assets.count else {
            throw PhotoLibraryError.backupVerificationFailed(
                expected: assets.count,
                verified: min(fetchedCopies.count, verifiedCount)
            )
        }

        // Only after full verification succeeds, delete the original assets.
        // iOS will display its standard confirmation prompt.
        progress(assets.count, assets.count, "等待 iOS 確認刪除…")
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }

        return assets.count
    }

    // MARK: - Restore (Real Copy Back to Library + Verify) -> Then Remove Backup Copies

    func restoreFromBackup(
        backupAssets: [PHAsset],
        progress: @escaping (Int, Int, String) -> Void
    ) async throws -> Int {
        guard !backupAssets.isEmpty else { return 0 }

        let backupIDs = Set(backupAssets.map(\.localIdentifier))
        var restoredCopyIDs: [String] = []
        restoredCopyIDs.reserveCapacity(backupAssets.count)

        for (index, backupAsset) in backupAssets.enumerated() {
            progress(index, backupAssets.count, "還原相片中 \(index + 1) / \(backupAssets.count)…")
            do {
                let newID = try await createRealCopy(of: backupAsset, addToAlbum: nil)
                restoredCopyIDs.append(newID)
            } catch {
                let name = Self.originalFilename(for: backupAsset)
                throw PhotoLibraryError.restoreCopyFailed(name.isEmpty ? "photo" : name)
            }
        }

        // Verify all restored copies exist as distinct new assets before removing backup copies
        progress(backupAssets.count, backupAssets.count, "驗證還原相片…")
        let distinctRestoredIDs = restoredCopyIDs.filter { !backupIDs.contains($0) }
        let verifiedAssets = PHAsset.fetchAssets(withLocalIdentifiers: distinctRestoredIDs, options: nil)
        guard verifiedAssets.count == backupAssets.count else {
            throw PhotoLibraryError.restoreVerificationFailed(
                expected: backupAssets.count,
                verified: verifiedAssets.count
            )
        }

        // Remove the selected backup copies from Duplicate Backup / library
        progress(backupAssets.count, backupAssets.count, "移除已還原嘅備份副本…")
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(backupAssets as NSArray)
        }

        return backupAssets.count
    }
}
