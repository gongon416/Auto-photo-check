import Foundation
import Photos
import Combine
import SwiftUI

@MainActor
final class PhotoStore: ObservableObject {
    let service = PhotoLibraryService()

    // Navigation & authorization
    @Published var screen: AppScreen = .dateSelection
    @Published var authStatus: PHAuthorizationStatus = .notDetermined
    @Published var isLoadingLibrary = false

    // Library index
    @Published var allLibraryItems: [LibraryPhotoItem] = []
    @Published var availableAlbums: [AlbumOption] = []
    @Published var selectedAlbumID: String? = nil
    @Published var hasChosenAlbum = false
    @Published var totalCount = 0
    @Published var selectedSources: Set<DetectedSource> = []
    @Published var savedResultCount: Int = 0
    var hasSavedResults: Bool { savedResultCount > 0 }

    // Saved scan cache (fingerprints + last result set)
    private struct CachedEntry: Codable {
        let modificationDate: Date?
        let fingerprint: PhotoFingerprint
    }
    private struct SavedScanState: Codable {
        var photoIDs: [String]
        var selectedYears: [Int]
        var selectedMonths: [Int]
        var selectedAlbumID: String?
        var savedAt: Date
        var filePaths: [String]? = nil
        var sourceMode: Int? = nil
        var folderPath: String? = nil
    }
    private var fingerprintCache: [String: CachedEntry] = [:]
    private var savedState: SavedScanState?

    init() {
        loadCacheFromDisk()
    }

    private var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("AutoPhotoCheck", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private var cacheFileURL: URL { cacheDirectory.appendingPathComponent("fingerprint-cache.json") }
    private var savedStateFileURL: URL { cacheDirectory.appendingPathComponent("saved-scan.json") }

    private func loadCacheFromDisk() {
        if let data = try? Data(contentsOf: cacheFileURL),
           let decoded = try? JSONDecoder().decode([String: CachedEntry].self, from: data) {
            fingerprintCache = decoded
        }
        if let data = try? Data(contentsOf: savedStateFileURL),
           let decoded = try? JSONDecoder().decode(SavedScanState.self, from: data) {
            savedState = decoded
        }
    }

    private func saveCacheToDisk() {
        let cache = fingerprintCache
        let state = savedState
        let cacheURL = cacheFileURL
        let stateURL = savedStateFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(cache) {
                try? data.write(to: cacheURL, options: .atomic)
            }
            if let state, let data = try? JSONEncoder().encode(state) {
                try? data.write(to: stateURL, options: .atomic)
            }
        }
    }

    private func clearSavedScan() {
        fingerprintCache = [:]
        savedState = nil
        savedResultCount = 0
        try? FileManager.default.removeItem(at: cacheFileURL)
        try? FileManager.default.removeItem(at: savedStateFileURL)
    }

    func selectAlbum(_ albumID: String?) {
        selectedAlbumID = albumID; hasChosenAlbum = true; selectedSources = []
        Task { await loadSelectedAlbum() }
    }
    func changeAlbum() { sourceMode = 0; folderStage = 0; hasChosenAlbum = false; allLibraryItems = []; selectedYears = []; selectedMonths = Set(1...12); selectedSources = [] }
    func toggleSource(_ s: DetectedSource) { if selectedSources.contains(s) { selectedSources.remove(s) } else { selectedSources.insert(s) } }
    func loadAlbumList() async {
        isLoadingLibrary = true; defer { isLoadingLibrary = false }
        let r = await Task.detached(priority: .userInitiated) { [service] in (service.fetchAlbumOptions(), service.totalPhotoCount()) }.value
        availableAlbums = r.0; totalCount = r.1; savedResultCount = savedState?.photoIDs.count ?? 0
    }
    func loadSelectedAlbum() async {
        isLoadingLibrary = true; defer { isLoadingLibrary = false }
        let id = selectedAlbumID
        let items = await Task.detached(priority: .userInitiated) { [service] in service.fetchItems(albumID: id) }.value
        allLibraryItems = items; selectedYears = Set(items.map(\.year).filter { $0 > 0 }); selectedMonths = Set(1...12)
    }

    func continueSavedResults() {
        guard let state = savedState else { return }
        selectedAlbumID = state.selectedAlbumID; selectedYears = Set(state.selectedYears); selectedMonths = Set(state.selectedMonths)
        sourceMode = state.sourceMode ?? 1
        isBusy = true; busyTitle = "讀取上次結果…"; busyProgress = 0
        Task {
            var items: [LibraryPhotoItem] = []
            if let paths = state.filePaths, !paths.isEmpty {
                if let fp = state.folderPath { folderStack = [URL(fileURLWithPath: fp)] }
                let cal = Calendar.current
                items = paths.compactMap { path in
                    let u = URL(fileURLWithPath: path)
                    guard FileManager.default.fileExists(atPath: path) else { return nil }
                    let d = (try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? nil
                    var y=0,m=0; if let d { let c=cal.dateComponents([.year,.month],from:d); y=c.year ?? 0; m=c.month ?? 0 }
                    return LibraryPhotoItem(id: path, asset: nil, fileURL: u, originName: u.deletingLastPathComponent().lastPathComponent,
                        year: y, month: m, creationDate: d, modificationDate: d, pixelWidth: 0, pixelHeight: 0,
                        source: Self.detectFileSource(filename: u.lastPathComponent, folderName: u.deletingLastPathComponent().lastPathComponent),
                        filename: u.lastPathComponent, albumIDs: [])
                }
            } else {
                let ids = state.photoIDs
                items = await Task.detached(priority: .userInitiated) { [service] in service.fetchItems(ids: ids) }.value
            }
            scannedPhotos = items.compactMap { item in
                guard let e = fingerprintCache[item.id], e.modificationDate == item.modificationDate else { return nil }
                return ScannedPhoto(id: item.id, item: item, fingerprint: e.fingerprint)
            }
            isBusy = false
            guard !scannedPhotos.isEmpty else { savedResultCount = 0; return }
            activeSource = .all; typeFilter = .all; similarity = 0; recomputeGroups(resetSelection: true); screen = .results
        }
    }

    // Start screen & results filter selections (years & months)
    @Published var selectedYears: Set<Int> = []
    @Published var selectedMonths: Set<Int> = Set(1...12)

    // Scanned results & filters
    @Published var scannedPhotos: [ScannedPhoto] = []
    @Published var activeSource: PhotoSource = .all
    @Published var similarity: Int = 0
    @Published var typeFilter: DuplicateTypeFilter = .all
    @Published var showNonDuplicates = false
    @Published var groups: [DuplicateGroup] = []
    @Published var roleById: [String: DuplicateRole] = [:]
    @Published var selectedIds: Set<String> = []

    // Progress overlay
    @Published var isBusy = false
    @Published var busyTitle = ""
    @Published var busyProgress: Double = 0
    private var scanTask: Task<Void, Never>?

    // Restore sheet
    @Published var showRestoreSheet = false
    @Published var backupItems: [BackupItem] = []
    @Published var selectedBackupIds: Set<String> = []

    // Toast / alert feedback
    @Published var toastMessage: String?
    @Published var alertMessage: String?
    private var toastTask: Task<Void, Never>?

    // MARK: - Derived Year/Month Counts


    var visibleGroups: [DuplicateGroup] {
        switch typeFilter {
        case .all: return groups
        case .exact: return groups.filter(\.isExact)
        case .similar: return groups.filter { !$0.isExact }
        }
    }
    func typeCount(_ filter: DuplicateTypeFilter) -> Int {
        switch filter {
        case .all: return groups.count
        case .exact: return groups.filter(\.isExact).count
        case .similar: return groups.filter { !$0.isExact }.count
        }
    }
    var nonDuplicatePhotos: [ScannedPhoto] {
        let groupedIDs = Set(groups.flatMap { $0.items.map(\.id) })
        return dateFilteredScannedPhotos.filter { $0.source.matches(activeSource) && !groupedIDs.contains($0.id) }
    }
    func setTypeFilter(_ filter: DuplicateTypeFilter) { typeFilter = filter }

    var albumFilteredItems: [LibraryPhotoItem] { allLibraryItems }

    var availableYears: [YearCount] {
        var counts: [Int: Int] = [:]
        for item in albumFilteredItems where item.year > 0 && (selectedSources.isEmpty || selectedSources.contains(item.source)) {
            counts[item.year, default: 0] += 1
        }
        return counts.keys.sorted(by: >).map { YearCount(year: $0, count: counts[$0] ?? 0) }
    }

    var hasUndatedPhotos: Bool {
        allLibraryItems.contains { $0.year == 0 }
    }

    var availableMonthCountsForStart: [MonthCount] {
        var counts = [Int](repeating: 0, count: 13)
        for item in albumFilteredItems where selectedSources.isEmpty || selectedSources.contains(item.source) {
            if item.year == 0 || selectedYears.contains(item.year) {
                if item.month >= 1 && item.month <= 12 {
                    counts[item.month] += 1
                }
            }
        }
        return (1...12).map { MonthCount(month: $0, count: counts[$0]) }
    }

    var matchingLibraryItems: [LibraryPhotoItem] {
        albumFilteredItems.filter { item in
            if !(selectedSources.isEmpty || selectedSources.contains(item.source)) { return false }
            if item.year == 0 {
                return !selectedYears.isEmpty && !selectedMonths.isEmpty
            }
            return selectedYears.contains(item.year) && selectedMonths.contains(item.month)
        }
    }

    var scannedYears: [Int] {
        let years = Set(scannedPhotos.map(\.year).filter { $0 > 0 })
        return years.sorted(by: >)
    }

    func sourceCount(_ source: PhotoSource) -> Int {
        dateFilteredScannedPhotos.filter { $0.source.matches(source) }.count
    }

    private var dateFilteredScannedPhotos: [ScannedPhoto] {
        scannedPhotos.filter { photo in
            if photo.year == 0 {
                return !selectedYears.isEmpty && !selectedMonths.isEmpty
            }
            return selectedYears.contains(photo.year) && selectedMonths.contains(photo.month)
        }
    }

    var visibleFilteredCount: Int {
        dateFilteredScannedPhotos.filter { $0.source.matches(activeSource) }.count
    }

    var isAllSuggestedSelected: Bool {
        var suggestedCount = 0
        var selectedSuggested = 0
        var selectedKeep = 0
        for (id, role) in roleById {
            let isSel = selectedIds.contains(id)
            if role == .delete {
                suggestedCount += 1
                if isSel { selectedSuggested += 1 }
            } else if isSel {
                selectedKeep += 1
            }
        }
        return suggestedCount > 0 && selectedSuggested == suggestedCount && selectedKeep == 0
    }

    var hasAnySuggestedDelete: Bool {
        roleById.values.contains(.delete)
    }

    // MARK: - Launch & Authorization

    func onLaunch() async {
        let current = service.currentAuthorizationStatus()
        authStatus = current

        if current == .notDetermined {
            let updated = await service.requestReadWriteAuthorization()
            authStatus = updated
        }

        if authStatus == .authorized || authStatus == .limited {
            await loadAlbumList()
        }
    }

    func requestPermissionAgain() async {
        let updated = await service.requestReadWriteAuthorization()
        authStatus = updated
        if updated == .authorized || updated == .limited {
            await loadAlbumList()
        }
    }

    func loadLibrary(resetDateSelection: Bool) async { await loadAlbumList() }

    // MARK: - Year / Month Toggles

    func toggleYear(_ year: Int, inResults: Bool = false) {
        if selectedYears.contains(year) {
            selectedYears.remove(year)
        } else {
            selectedYears.insert(year)
        }
        if inResults {
            recomputeGroups(resetSelection: false)
        }
    }

    func toggleMonth(_ month: Int, inResults: Bool = false) {
        if selectedMonths.contains(month) {
            selectedMonths.remove(month)
        } else {
            selectedMonths.insert(month)
        }
        if inResults {
            recomputeGroups(resetSelection: false)
        }
    }

    func setSource(_ source: PhotoSource) {
        guard activeSource != source else { return }
        activeSource = source
        recomputeGroups(resetSelection: false)
    }

    func setSimilarity(_ newValue: Int) {
        let clamped = max(0, min(15, newValue))
        guard similarity != clamped else { return }
        similarity = clamped
        recomputeGroups(resetSelection: false)
    }

    // MARK: - Scanning

    private func imageData(for item: LibraryPhotoItem) async -> Data? {
        if let url = item.fileURL { return try? Data(contentsOf: url) }
        if let asset = item.asset { return await service.fetchImageData(for: asset, version: .current) }
        return nil
    }
    func startScan() {
        let targets = matchingLibraryItems
        guard !targets.isEmpty else { return }

        scanTask?.cancel()
        isBusy = true
        busyProgress = 0
        busyTitle = "掃描中 0 / \(targets.count)"

        scanTask = Task {
            var results: [ScannedPhoto] = []
            results.reserveCapacity(targets.count)
            let total = targets.count

            for (idx, item) in targets.enumerated() {
                if Task.isCancelled { break }

                if let entry = fingerprintCache[item.id],
                   entry.modificationDate == item.modificationDate {
                    results.append(ScannedPhoto(id: item.id, item: item, fingerprint: entry.fingerprint))
                } else if let data = await imageData(for: item) {
                    let fp = await Task.detached(priority: .userInitiated) {
                        PhotoHashService.computeFingerprint(
                            from: data,
                            pixelWidth: item.pixelWidth,
                            pixelHeight: item.pixelHeight
                        )
                    }.value
                    fingerprintCache[item.id] = CachedEntry(modificationDate: item.modificationDate, fingerprint: fp)
                    results.append(ScannedPhoto(id: item.id, item: item, fingerprint: fp))
                }
                if (idx + 1) % 100 == 0 {
                    savedState = SavedScanState(photoIDs: results.map(\.id), selectedYears: Array(selectedYears), selectedMonths: Array(selectedMonths), selectedAlbumID: selectedAlbumID, savedAt: Date(), filePaths: results.compactMap { $0.item.fileURL?.path }, sourceMode: sourceMode, folderPath: folderStack.last?.path)
                    savedResultCount = results.count
                    saveCacheToDisk()
                }

                busyProgress = Double(idx + 1) / Double(total)
                busyTitle = "掃描中 \(idx + 1) / \(total)"
            }

            let cancelled = Task.isCancelled
            isBusy = false
            scanTask = nil

            if !results.isEmpty {
                savedState = SavedScanState(photoIDs: results.map(\.id), selectedYears: Array(selectedYears), selectedMonths: Array(selectedMonths), selectedAlbumID: selectedAlbumID, savedAt: Date(), filePaths: results.compactMap { $0.item.fileURL?.path }, sourceMode: sourceMode, folderPath: folderStack.last?.path)
                savedResultCount = results.count
            }
            saveCacheToDisk()

            if cancelled {
                if !results.isEmpty {
                    showToast("已停止，掃咗嘅 \(results.count) 張已儲存")
                }
                return
            }

            scannedPhotos = results
            activeSource = .all
            typeFilter = .all
            similarity = 0
            recomputeGroups(resetSelection: true)
            screen = .results
        }
    }

    func cancelActiveTask() {
        scanTask?.cancel()
        scanTask = nil
        isBusy = false
    }

    // MARK: - Grouping & Selection

    func recomputeGroups(resetSelection: Bool) {
        let candidates = dateFilteredScannedPhotos.filter { $0.source.matches(activeSource) }
        let grouped = PhotoHashService.groupDuplicates(photos: candidates, tolerance: similarity)

        var roles: [String: DuplicateRole] = [:]
        for group in grouped {
            for item in group.items {
                roles[item.id] = item.role
            }
        }

        groups = grouped
        roleById = roles

        if resetSelection {
            selectedIds = Set(roles.compactMap { id, role in role == .delete ? id : nil })
        } else {
            selectedIds = selectedIds.filter { roles[$0] != nil }
        }
    }

    func toggleCardSelection(_ id: String) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    func toggleSuggestedSelection() {
        if isAllSuggestedSelected {
            selectedIds.removeAll()
        } else {
            selectedIds = Set(roleById.compactMap { id, role in role == .delete ? id : nil })
        }
    }

    func clearSelection() {
        selectedIds.removeAll()
    }

    func backToAlbumSelection() async {
        cancelActiveTask()
        activeSource = .all
        similarity = 0
        screen = .dateSelection
        changeAlbum()
        await loadAlbumList()
    }

    func resetAll() async {
        cancelActiveTask()
        clearSavedScan()
        selectedAlbumID = nil
        scannedPhotos = []
        groups = []
        roleById = [:]
        selectedIds = []
        activeSource = .all
        similarity = 0
        screen = .dateSelection
        changeAlbum()
        await loadAlbumList()
        showToast("已清空重來")
    }

    // MARK: - Backup (Real Copy + Verify) & Delete Originals

    // MARK: - Backup folder (user-chosen, not Photos album)
    @Published var showBackupPicker = false
    @Published var backupFolderName: String? = nil
    @Published var showRemoveBackupAlert = false
    private var pendingAction: String? = nil // "delete" or "restore"
    private var restoredBackupIds: [String] = []
    private var backupFolderURL: URL? {
        guard let data = UserDefaults.standard.data(forKey: "backupFolderBookmark") else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        return url
    }
    func refreshBackupFolderName() { backupFolderName = backupFolderURL?.lastPathComponent }
    func setBackupFolder(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: "backupFolderBookmark")
        }
        backupFolderName = url.lastPathComponent
        let action = pendingAction; pendingAction = nil
        if action == "delete" { Task { await deleteSelectedWithBackup() } }
        else if action == "restore" { openRestoreSheet() }
    }
    private func withBackupFolder<T>(_ body: (URL) async throws -> T) async rethrows -> T? {
        guard let url = backupFolderURL else { return nil }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try await body(url)
    }
    private var backupRecordsName: String { "backup-records.json" }
    private func loadBackupRecords(in folder: URL) -> [BackupItem] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(backupRecordsName)),
              let items = try? JSONDecoder().decode([BackupItem].self, from: data) else { return [] }
        return items.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.fileName).path) }
    }
    private func saveBackupRecords(_ items: [BackupItem], in folder: URL) {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: folder.appendingPathComponent(backupRecordsName))
        }
    }
    private func uniqueURL(in folder: URL, filename: String) -> URL {
        var candidate = folder.appendingPathComponent(filename)
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            candidate = folder.appendingPathComponent(name); n += 1
        }
        return candidate
    }

    func deleteSelectedWithBackup() async {
        let toDelete = scannedPhotos.filter { selectedIds.contains($0.id) }
        guard !toDelete.isEmpty else { return }
        guard backupFolderURL != nil else { pendingAction = "delete"; showBackupPicker = true; return }
        isBusy = true; busyProgress = 0; busyTitle = "備份去 Backup folder…"
        defer { isBusy = false }
        do {
            var backedUp = 0
            let ok = try await withBackupFolder { folder -> Bool in
                var records = loadBackupRecords(in: folder)
                for (idx, photo) in toDelete.enumerated() {
                    busyTitle = "備份中 \(idx + 1) / \(toDelete.count)"
                    busyProgress = Double(idx) / Double(toDelete.count)
                    let isFolder = photo.item.fileURL != nil
                    let rawName = isFolder ? photo.item.filename :
                        (photo.item.asset.map { PhotoLibraryService.originalFilename(for: $0) } ?? "")
                    let filename = rawName.isEmpty ? "IMG_\(idx + 1).jpg" : rawName
                    let dest = uniqueURL(in: folder, filename: filename)
                    var success = false
                    if let src = photo.item.fileURL {
                        success = (try? FileManager.default.copyItem(at: src, to: dest)) != nil
                    } else if let asset = photo.item.asset {
                        success = await service.exportOriginal(asset: asset, to: dest)
                    }
                    let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    guard success, size > 0 else { return false }
                    records.append(BackupItem(id: UUID().uuidString, fileName: dest.lastPathComponent,
                        originalPath: photo.item.fileURL?.path ?? photo.id,
                        originKind: isFolder ? "folder" : "album",
                        originName: photo.item.originName, creationDate: photo.item.creationDate, backupDate: Date()))
                    backedUp += 1
                }
                saveBackupRecords(records, in: folder)
                return backedUp == toDelete.count
            }
            guard ok == true else { alertMessage = "備份驗證失敗，未刪除任何原相。"; return }
            // Delete originals
            busyTitle = "刪除原相…"
            let assets = toDelete.compactMap(\.item.asset)
            if !assets.isEmpty { try await service.deleteAssets(assets) }
            for photo in toDelete {
                if let url = photo.item.fileURL { try? FileManager.default.removeItem(at: url) }
            }
            let deletedIDs = Set(toDelete.map(\.id))
            scannedPhotos.removeAll { deletedIDs.contains($0.id) }
            allLibraryItems.removeAll { deletedIDs.contains($0.id) }
            selectedIds.subtract(deletedIDs)
            if var state = savedState {
                state.photoIDs.removeAll { deletedIDs.contains($0) }
                state.filePaths?.removeAll { deletedIDs.contains($0) }
                savedState = state; savedResultCount = state.photoIDs.count; saveCacheToDisk()
            }
            recomputeGroups(resetSelection: false)
            showToast("已備份去 Backup folder 並刪除 \(toDelete.count) 張")
        } catch let error as NSError where error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
            alertMessage = "你已取消刪除。備份已安全儲存喺 Backup folder，原相冇被刪除。"
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: - Restore from Backup folder
    func openRestoreSheet() {
        guard let folder = backupFolderURL else { pendingAction = "restore"; showBackupPicker = true; return }
        let access = folder.startAccessingSecurityScopedResource()
        backupItems = loadBackupRecords(in: folder).sorted { $0.backupDate > $1.backupDate }
        if access { folder.stopAccessingSecurityScopedResource() }
        selectedBackupIds = []
        showRestoreSheet = true
    }
    func toggleBackupSelection(_ id: String) {
        if selectedBackupIds.contains(id) { selectedBackupIds.remove(id) } else { selectedBackupIds.insert(id) }
    }
    func toggleAllBackupSelection() {
        if selectedBackupIds.count == backupItems.count { selectedBackupIds.removeAll() }
        else { selectedBackupIds = Set(backupItems.map(\.id)) }
    }
    func restoreSelectedBackupItems() async {
        let chosen = backupItems.filter { selectedBackupIds.contains($0.id) }
        guard !chosen.isEmpty, backupFolderURL != nil else { return }
        showRestoreSheet = false
        isBusy = true; busyProgress = 0; busyTitle = "還原中…"
        defer { isBusy = false }
        do {
            var restored = 0
            _ = try await withBackupFolder { folder -> Bool in
                for (idx, item) in chosen.enumerated() {
                    busyTitle = "還原中 \(idx + 1) / \(chosen.count)"
                    busyProgress = Double(idx) / Double(chosen.count)
                    let src = folder.appendingPathComponent(item.fileName)
                    if item.originKind == "folder" {
                        let original = URL(fileURLWithPath: item.originalPath)
                        let destFolder = original.deletingLastPathComponent()
                        try FileManager.default.createDirectory(at: destFolder, withIntermediateDirectories: true)
                        let dest = uniqueURL(in: destFolder, filename: original.lastPathComponent)
                        try FileManager.default.copyItem(at: src, to: dest)
                    } else {
                        try await service.importPhoto(fileURL: src, creationDate: item.creationDate)
                    }
                    restored += 1
                }
                return restored == chosen.count
            }
            guard restored == chosen.count else { alertMessage = "還原未完成，備份檔保留。"; return }
            restoredBackupIds = chosen.map(\.id)
            showRemoveBackupAlert = true
            showToast("已還原 \(restored) 張")
        } catch {
            alertMessage = error.localizedDescription
        }
    }
    func removeRestoredBackupFiles() {
        guard let folder = backupFolderURL else { return }
        let access = folder.startAccessingSecurityScopedResource()
        var records = loadBackupRecords(in: folder)
        for item in records where restoredBackupIds.contains(item.id) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.fileName))
        }
        records.removeAll { restoredBackupIds.contains($0.id) }
        saveBackupRecords(records, in: folder)
        if access { folder.stopAccessingSecurityScopedResource() }
        restoredBackupIds = []
    }

    // MARK: - Toast



    // MARK: - Files Folder browsing (direct files only, no subfolders)
    struct FolderEntry: Identifiable { let id: String; let name: String; let url: URL; let imageCount: Int }
    struct FolderFile: Identifiable { let id: String; let url: URL; let date: Date?; let year: Int; let month: Int }
    @Published var sourceMode = 0
    // sourceMode: 0=choose, 1=album, 2=folder
    @Published var folderStack: [URL] = []
    @Published var folderSubfolders: [FolderEntry] = []
    @Published var folderFiles: [FolderFile] = []
    @Published var folderStage = 0 // 0=browsing, 1=filter, 2=results
    @Published var folderGroups: [[FolderFile]] = []
    @Published var folderScannedCount = 0
    private var folderRootURL: URL?
    private static let imageExts: Set<String> = ["jpg","jpeg","png","heic","heif","gif","bmp","tiff","webp"]
    var currentFolderName: String { folderStack.last?.lastPathComponent ?? "" }
    var currentFolderImageCount: Int { folderStack.last.map { Self.directImages(in: $0).count } ?? 0 }
    var folderYears: [YearCount] {
        var c:[Int:Int]=[:]; for f in folderFiles where f.year>0 { c[f.year,default:0]+=1 }
        return c.keys.sorted(by:>).map{YearCount(year:$0,count:c[$0] ?? 0)}
    }
    var folderMatchingFiles: [FolderFile] {
        folderFiles.filter{ $0.year==0 ? (!selectedYears.isEmpty && !selectedMonths.isEmpty) : (selectedYears.contains($0.year) && selectedMonths.contains($0.month)) }
    }
    private static func directImages(in url: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey,.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter{ u in
            let isDir = (try? u.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) ?? false
            return !isDir && imageExts.contains(u.pathExtension.lowercased())
        }
    }
    func chooseAlbumSource() { sourceMode = 1 }
    func startFolder(_ url: URL) {
        if let old = folderRootURL { old.stopAccessingSecurityScopedResource() }
        _ = url.startAccessingSecurityScopedResource()
        folderRootURL = url; sourceMode = 2; folderStage = 0; folderStack = [url]; refreshFolder()
    }
    func openSubfolder(_ entry: FolderEntry) { folderStack.append(entry.url); refreshFolder() }
    func folderBack() {
        if folderStage > 0 { folderStage = 0; hasChosenAlbum = false; return }
        if folderStack.count > 1 { folderStack.removeLast(); refreshFolder() }
        else { sourceMode = 0; folderStack = [] }
    }
    private func refreshFolder() {
        guard let cur = folderStack.last else { folderSubfolders = []; return }
        let items = (try? FileManager.default.contentsOfDirectory(at: cur, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        folderSubfolders = items.compactMap{ u in
            let isDir = (try? u.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { return nil }
            return FolderEntry(id: u.path, name: u.lastPathComponent, url: u, imageCount: Self.directImages(in: u).count)
        }.sorted{ $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func detectFileSource(filename: String, folderName: String) -> DetectedSource {
        let lower = (folderName + "/" + filename).lowercased()
        if lower.contains("screenshot") || lower.contains("截圖") || lower.contains("螢幕") { return .screenshot }
        if lower.contains("whatsapp") || lower.range(of: #"img-\d{8}-wa\d+"#, options: .regularExpression) != nil { return .whatsapp }
        if lower.contains("signal") { return .signal }
        if lower.contains("download") || lower.contains("下載") { return .download }
        return .camera
    }
    func prepareFolderScan() {
        guard let cur = folderStack.last else { return }
        let cal = Calendar.current
        let urls = Self.directImages(in: cur)
        allLibraryItems = urls.map { u in
            let d = (try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? nil
            var y=0,m=0; if let d { let c=cal.dateComponents([.year,.month],from:d); y=c.year ?? 0; m=c.month ?? 0 }
            let img = UIImage(contentsOfFile: u.path)
            return LibraryPhotoItem(id: u.path, asset: nil, fileURL: u, originName: cur.lastPathComponent,
                year: y, month: m, creationDate: d, modificationDate: d,
                pixelWidth: Int(img?.size.width ?? 0), pixelHeight: Int(img?.size.height ?? 0),
                source: Self.detectFileSource(filename: u.lastPathComponent, folderName: cur.lastPathComponent),
                filename: u.lastPathComponent, albumIDs: [])
        }
        folderFiles = allLibraryItems.map { FolderFile(id: $0.id, url: $0.fileURL!, date: $0.creationDate, year: $0.year, month: $0.month) }
        selectedYears = Set(allLibraryItems.map(\.year).filter{$0>0})
        selectedMonths = Set(1...12); selectedSources = []
        hasChosenAlbum = true; folderStage = 1
    }
    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }
}
