import SwiftUI
import Photos
import UIKit
import UniformTypeIdentifiers

struct DateSelectionView: View {
    @ObservedObject var store: PhotoStore
    @State private var showFolderPicker = false

    private let yearColumns = [GridItem(.adaptive(minimum: 96), spacing: 8)]
    private let monthColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            if store.authStatus == .denied || store.authStatus == .restricted {
                permissionDeniedView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerView
                        if store.sourceMode == 0 {
                            if store.hasSavedResults { savedResultsButton }
                            sourceChooser
                        } else if store.sourceMode == 2 && store.folderStage == 0 {
                            folderSection
                        } else if !store.hasChosenAlbum {
                            albumsSection
                        } else if store.isLoadingLibrary {
                            loadingCard
                        } else {
                            chosenAlbumBar
                            sourcesSection
                            yearsSection
                            monthsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
                VStack(spacing: 12) {
                    if store.hasChosenAlbum && !store.isLoadingLibrary { confirmScanButton }
                    bottomBar
                }
                .padding(14)
                .clayCard(radius: 28)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
        }
        .background(Theme.bg)
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.startFolder(url) }
        }
        .fileImporter(isPresented: $store.showBackupPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.setBackupFolder(url) }
        }
        .sheet(isPresented: $store.showRestoreSheet) { RestoreSheetView(store: store) }
        .alert("移除備份檔？", isPresented: $store.showRemoveBackupAlert) {
            Button("移除", role: .destructive) { store.removeRestoredBackupFiles() }
            Button("保留", role: .cancel) { }
        } message: { Text("已還原嘅相，移唔移除 Backup folder 入面嘅備份檔？") }
    }

    private var headerView: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Auto Photo Check")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text)
            Spacer()
            if store.totalCount > 0 {
                Text("共 \(store.totalCount) 張")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.subText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.card, in: Capsule())
            }
        }
    }

    private var savedResultsButton: some View {
        Button {
            store.continueSavedResults()
        } label: {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                Text("繼續上次結果（\(store.savedResultCount) 張）")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .opacity(0.7)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(Theme.sage, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }


    private var sourceChooser: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("1. 揀來源").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.subText)
            Button { store.chooseAlbumSource() } label: {
                HStack { Image(systemName: "photo.on.rectangle"); Text("相簿（iPhone Photos）").font(.system(size: 16, weight: .bold)); Spacer(); Image(systemName: "chevron.right") }
                    .padding(.horizontal, 14).frame(height: 54)
                    .background(Theme.chipBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.text)
            }.buttonStyle(.plain)
            Button { showFolderPicker = true } label: {
                HStack { Image(systemName: "folder"); Text("Folder（Files）").font(.system(size: 16, weight: .bold)); Spacer(); Image(systemName: "chevron.right") }
                    .padding(.horizontal, 14).frame(height: 54)
                    .background(Theme.chipBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.text)
            }.buttonStyle(.plain)
        }.padding(14)
        .clayCard()
    }
    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { store.folderBack() } label: { Image(systemName: "chevron.left"); Text("返回") }.font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(store.currentFolderName).font(.system(size: 16, weight: .bold)).lineLimit(1)
            }
            Text("撳入 sub-folder，或者掃描呢一層（只掃呢層直接嘅相）")
                .font(.system(size: 13)).foregroundStyle(Theme.subText)
            ForEach(store.folderSubfolders) { sub in
                Button { store.openSubfolder(sub) } label: {
                    HStack {
                        Image(systemName: "folder.fill").foregroundStyle(Theme.sand)
                        Text(sub.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        Spacer(); Text("\(sub.imageCount) 張").font(.system(size: 13)).foregroundStyle(Theme.subText)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.subText)
                    }.padding(.horizontal, 14).frame(height: 50)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.text)
                }.buttonStyle(.plain)
            }
            Button { store.prepareFolderScan() } label: {
                Text("掃描呢個 folder（\(store.currentFolderImageCount) 張）").font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(store.currentFolderImageCount > 0 ? Theme.steel : Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
            }.disabled(store.currentFolderImageCount == 0).buttonStyle(.plain)
        }
    }
    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("2. 揀相簿").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.subText)
            if store.isLoadingLibrary {
                HStack { ProgressView(); Text("讀取相簿名單…").foregroundStyle(Theme.subText) }.padding(.vertical, 20)
            } else {
                albumRow(title: "全部相片", count: store.totalCount) { store.selectAlbum(nil) }
                ForEach(store.availableAlbums) { album in
                    albumRow(title: album.title, count: album.count) { store.selectAlbum(album.id) }
                }
            }
        }
        .padding(14)
        .clayCard()
    }
    private func albumRow(title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer(); Text("\(count) 張").font(.system(size: 13)).foregroundStyle(Theme.subText)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.subText)
            }.padding(.horizontal, 14).frame(height: 50)
            .background(Theme.chipBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(Theme.text)
        }.buttonStyle(.plain)
    }
    private var chosenAlbumBar: some View {
        HStack {
            Text(store.sourceMode == 2 ? store.currentFolderName : (store.selectedAlbumID == nil ? "全部相片" : (store.availableAlbums.first { $0.id == store.selectedAlbumID }?.title ?? "已揀相簿")))
                .font(.system(size: 16, weight: .bold)).lineLimit(1)
            Text("\(store.allLibraryItems.count) 張").font(.system(size: 13)).foregroundStyle(Theme.subText)
            Spacer(); Button(store.sourceMode == 2 ? "換 folder" : "換相簿") { if store.sourceMode == 2 { store.folderBack() } else { store.changeAlbum() } }.font(.system(size: 14, weight: .semibold))
        }.padding(14)
        .clayCard()
    }
    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("2. 來源（可多選，唔揀 = 全部）").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.subText)
            HStack(spacing: 8) { sourceChip("WhatsApp", .whatsapp); sourceChip("Signal", .signal); sourceChip("Screenshot", .screenshot) }
            HStack(spacing: 8) { sourceChip("下載", .download); sourceChip("相機", .camera) }
        }.padding(14)
        .clayCard()
    }
    private func sourceChip(_ title: String, _ source: DetectedSource) -> some View {
        let sel = store.selectedSources.contains(source)
        return Button { store.toggleSource(source) } label: {
            Text(title).font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(sel ? Theme.steel : Theme.chipBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(sel ? .white : .primary)
        }.buttonStyle(.plain)
    }
    private func albumChip(title: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                Text("\(count) 張")
                    .font(.system(size: 11.5, weight: .medium))
                    .opacity(isSelected ? 0.88 : 0.65)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                isSelected ? Theme.steel : Theme.chipBg,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .foregroundStyle(isSelected ? Color.white : Theme.text)
        }
        .buttonStyle(.plain)
    }

    private var loadingCard: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("讀取相簿中…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.subText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .clayCard()
    }

    private var emptyLibraryCard: some View {
        VStack(spacing: 8) {
            Text("相簿暫時冇相片")
                .font(.system(size: 17, weight: .bold))
            if store.authStatus == .limited {
                Text("你只授權咗部分相片，可以喺設定開放更多。")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.subText)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 16)
        .clayCard()
    }

    private var yearsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("3. 年份（可多選）")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.subText)
            LazyVGrid(columns: yearColumns, spacing: 8) {
                ForEach(store.availableYears) { entry in
                    let isSelected = store.selectedYears.contains(entry.year)
                    Button {
                        store.toggleYear(entry.year, inResults: false)
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(String(entry.year)) 年")
                                .font(.system(size: 15, weight: .bold))
                            Text("\(entry.count) 張")
                                .font(.system(size: 12, weight: .medium))
                                .opacity(isSelected ? 0.88 : 0.65)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? Theme.steel : Theme.chipBg,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? Color.white : Theme.text)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .clayCard()
    }

    private var monthsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("4. 月份（可多選）")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.subText)
            LazyVGrid(columns: monthColumns, spacing: 8) {
                ForEach(store.availableMonthCountsForStart) { entry in
                    let isSelected = store.selectedMonths.contains(entry.month)
                    Button {
                        store.toggleMonth(entry.month, inResults: false)
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(entry.month) 月")
                                .font(.system(size: 14, weight: .bold))
                            Text("\(entry.count)")
                                .font(.system(size: 11.5, weight: .medium))
                                .opacity(isSelected ? 0.88 : 0.65)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            isSelected ? Theme.steel : Theme.chipBg,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? Color.white : Theme.text)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .clayCard()
    }

    private var confirmScanButton: some View {
        let count = store.matchingLibraryItems.count
        return Button {
            store.startScan()
        } label: {
            Text("開始掃描（\(count) 張）")
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(count > 0 ? Theme.steel : Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(count > 0 ? Color.white : Color(uiColor: .systemGray))
        }
        .disabled(count == 0 || store.isLoadingLibrary || store.isBusy)
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        HStack {
            Button {
                store.openRestoreSheet()
            } label: {
                Text("還原相片")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color(uiColor: .separator).opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                Task { await store.resetAll() }
            } label: {
                Text("清空重來")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(Theme.chipBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .foregroundStyle(Theme.subText)
            }
            .buttonStyle(.plain)
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 46))
                .foregroundStyle(Theme.subText)
            Text("需要相簿讀取同寫入權限")
                .font(.system(size: 20, weight: .bold))
            Text("請喺 iOS 設定允許「所有相片」權限，先可以掃描、備份同整理重複相片。")
                .font(.system(size: 14))
                .foregroundStyle(Theme.subText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("打開設定")
                    .font(.system(size: 16, weight: .bold))
                    .padding(.horizontal, 28)
                    .frame(height: 48)
                    .background(Theme.steel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


