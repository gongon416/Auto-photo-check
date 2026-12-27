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
        selectedAlbumID = albumID
        selectedYears = Set(albumFilteredItems.map(\.year).filter { $0 > 0 })
        selectedMonths = Set(1...12)
    }

    func continueSavedResults() {
        guard let state = savedState else { return }
        selectedAlbumID = state.selectedAlbumID
        selectedYears = Set(state.selectedYears)
        selectedMonths = Set(state.selectedMonths)
        let wanted = Set(state.photoIDs)
        scannedPhotos = allLibraryItems.compactMap { item in
            guard wanted.contains(item.id),
                  let entry = fingerprintCache[item.id],
                  entry.modificationDate == item.modificationDate else { return nil }
            return ScannedPhoto(id: item.id, item: item, fingerprint: entry.fingerprint)
        }
        guard !scannedPhotos.isEmpty else {
            savedResultCount = 0
            return
        }
        activeSource = .all
        similarity = 0
        recomputeGroups(resetSelection: true)
        screen = .results
    }

    // Start screen & results filter selections (years & months)
    @Published var selectedYears: Set<Int> = []
    @Published var selectedMonths: Set<Int> = Set(1...12)

    // Scanned results & filters
    @Published var scannedPhotos: [ScannedPhoto] = []
    @Published var activeSource: PhotoSource = .all
    @Published var similarity: Int = 0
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

    var albumFilteredItems: [LibraryPhotoItem] {
        guard let selectedAlbumID else { return allLibraryItems }
        return allLibraryItems.filter { $0.albumIDs.contains(selectedAlbumID) }
    }

    var availableYears: [YearCount] {
        var counts: [Int: Int] = [:]
        for item in albumFilteredItems where item.year > 0 {
            counts[item.year, default: 0] += 1
        }
        return counts.keys.sorted(by: >).map { YearCount(year: $0, count: counts[$0] ?? 0) }
    }

    var hasUndatedPhotos: Bool {
        allLibraryItems.contains { $0.year == 0 }
    }

    var availableMonthCountsForStart: [MonthCount] {
        var counts = [Int](repeating: 0, count: 13)
        for item in albumFilteredItems {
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
            await loadLibrary(resetDateSelection: true)
        }
    }

    func requestPermissionAgain() async {
        let updated = await service.requestReadWriteAuthorization()
        authStatus = updated
        if updated == .authorized || updated == .limited {
            await loadLibrary(resetDateSelection: true)
        }
    }

    func loadLibrary(resetDateSelection: Bool) async {
        isLoadingLibrary = true
        defer { isLoadingLibrary = false }

        let items = await Task.detached(priority: .userInitiated) { [service] in
            service.fetchAllLibraryPhotos()
        }.value

        allLibraryItems = items
        let titles = service.fetchAlbumTitles()
        var albumCounts: [String: Int] = [:]
        for item in items {
            for albumID in item.albumIDs where titles[albumID] != nil {
                albumCounts[albumID, default: 0] += 1
            }
        }
        availableAlbums = albumCounts.compactMap { albumID, count in
            titles[albumID].map { AlbumOption(id: albumID, title: $0, count: count) }
        }.sorted { $0.count > $1.count }
        if let selectedAlbumID, titles[selectedAlbumID] == nil {
            self.selectedAlbumID = nil
        }
        if let state = savedState {
            let present = Set(items.map(\.id))
            savedResultCount = state.photoIDs.filter { present.contains($0) && fingerprintCache[$0] != nil }.count
        } else {
            savedResultCount = 0
        }
        if resetDateSelection {
            selectedYears = Set(albumFilteredItems.map(\.year).filter { $0 > 0 })
            selectedMonths = Set(1...12)
        } else {
            let existingYears = Set(items.map(\.year).filter { $0 > 0 })
            selectedYears = selectedYears.intersection(existingYears)
            if selectedYears.isEmpty {
                selectedYears = existingYears
            }
            if selectedMonths.isEmpty {
                selectedMonths = Set(1...12)
            }
        }
    }

    // MARK: - Year / Month Toggles

    func toggleYear(_ year: Int, inResults: Bool = false) {
        if selectedYears.contains(year) {
            selectedYears.remove(year)
        } else {
            selectedYears.insert(year)
        }
        if inResults {
            recomputeGroups(resetSelection: true)
        }
    }

    func toggleMonth(_ month: Int, inResults: Bool = false) {
        if selectedMonths.contains(month) {
            selectedMonths.remove(month)
        } else {
            selectedMonths.insert(month)
        }
        if inResults {
            recomputeGroups(resetSelection: true)
        }
    }

    func setSource(_ source: PhotoSource) {
        guard activeSource != source else { return }
        activeSource = source
        recomputeGroups(resetSelection: true)
    }

    func setSimilarity(_ newValue: Int) {
        let clamped = max(0, min(15, newValue))
        guard similarity != clamped else { return }
        similarity = clamped
        recomputeGroups(resetSelection: true)
    }

    // MARK: - Scanning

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
                } else if let data = await service.fetchImageData(for: item.asset, version: .current) {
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
                    savedState = SavedScanState(photoIDs: results.map(\.id), selectedYears: Array(selectedYears), selectedMonths: Array(selectedMonths), selectedAlbumID: selectedAlbumID, savedAt: Date())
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
                savedState = SavedScanState(photoIDs: results.map(\.id), selectedYears: Array(selectedYears), selectedMonths: Array(selectedMonths), selectedAlbumID: selectedAlbumID, savedAt: Date())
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
        await loadLibrary(resetDateSelection: false)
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
        await loadLibrary(resetDateSelection: true)
        showToast("已清空重來")
    }

    // MARK: - Backup (Real Copy + Verify) & Delete Originals

    func deleteSelectedWithBackup() async {
        let toDelete = scannedPhotos.filter { selectedIds.contains($0.id) }
        guard !toDelete.isEmpty else { return }

        let assets = toDelete.map(\.asset)
        let deletedIDs = Set(toDelete.map(\.id))

        isBusy = true
        busyProgress = 0
        busyTitle = "準備備份副本…"
        defer { isBusy = false }

        do {
            let count = try await service.backupAndDelete(assets: assets) { [weak self] done, total, label in
                Task { @MainActor in
                    self?.busyTitle = label
                    self?.busyProgress = total > 0 ? Double(done) / Double(total) : 0
                }
            }

            // Update scanned and library lists immediately
            scannedPhotos.removeAll { deletedIDs.contains($0.id) }
            allLibraryItems.removeAll { deletedIDs.contains($0.id) }
            selectedIds.subtract(deletedIDs)
            if var state = savedState {
                state.photoIDs.removeAll { deletedIDs.contains($0) }
                savedState = state
                savedResultCount = state.photoIDs.count
                saveCacheToDisk()
            }
            recomputeGroups(resetSelection: false)
            showToast("已備份並刪除 \(count) 張")
        } catch let error as NSError where error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
            alertMessage = "你已取消刪除。備份副本已安全儲存喺「\(PhotoLibraryService.backupAlbumName)」相簿，原相冇被刪除。"
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: - Restore from "Duplicate Backup" Album

    func openRestoreSheet() {
        let items = service.fetchBackupAssets()
        backupItems = items
        selectedBackupIds = Set(items.map(\.id))
        showRestoreSheet = true
    }

    func toggleBackupSelection(_ id: String) {
        if selectedBackupIds.contains(id) {
            selectedBackupIds.remove(id)
        } else {
            selectedBackupIds.insert(id)
        }
    }

    func toggleAllBackupSelection() {
        if selectedBackupIds.count == backupItems.count {
            selectedBackupIds.removeAll()
        } else {
            selectedBackupIds = Set(backupItems.map(\.id))
        }
    }

    func restoreSelectedBackupItems() async {
        let chosen = backupItems.filter { selectedBackupIds.contains($0.id) }
        guard !chosen.isEmpty else { return }

        showRestoreSheet = false
        isBusy = true
        busyProgress = 0
        busyTitle = "準備還原相片…"
        defer { isBusy = false }

        do {
            let count = try await service.restoreFromBackup(backupAssets: chosen.map(\.asset)) { [weak self] done, total, label in
                Task { @MainActor in
                    self?.busyTitle = label
                    self?.busyProgress = total > 0 ? Double(done) / Double(total) : 0
                }
            }
            await loadLibrary(resetDateSelection: false)
            showToast("已還原 \(count) 張相片")
        } catch let error as NSError where error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
            alertMessage = "已取消移除備份副本，還原相片已建立喺相簿入面。"
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: - Toast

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
