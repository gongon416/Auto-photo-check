
import SwiftUI
import Photos
import UniformTypeIdentifiers

struct ResultsView: View {
    @ObservedObject var store: PhotoStore
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    sourceTabs
                    typeFilterRow
                    similarityRow
                    yearMonthRow
                    actionRow
                    if store.visibleGroups.isEmpty {
                        Text("呢個篩選冇重複組。").font(.system(size: 15)).foregroundStyle(Theme.subText)
                            .frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(Array(store.visibleGroups.enumerated()), id: \.element.id) { idx, group in
                        groupCard(idx: idx, group: group)
                    }
                    nonDuplicatesSection
                }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 24)
            }
            deleteBar
        }
        .background(Theme.bg)
        .fileImporter(isPresented: $store.showBackupPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.setBackupFolder(url) }
        }
        .sheet(isPresented: $store.showRestoreSheet) { RestoreSheetView(store: store) }
        .alert("移除備份檔？", isPresented: $store.showRemoveBackupAlert) {
            Button("移除", role: .destructive) { store.removeRestoredBackupFiles() }
            Button("保留", role: .cancel) { }
        } message: { Text("已還原嘅相，移唔移除 Backup folder 入面嘅備份檔？") }
    }

    private var header: some View {
        HStack {
            Button { Task { await store.backToAlbumSelection() } } label: {
                Image(systemName: "chevron.left"); Text("返回")
            }.font(.system(size: 15, weight: .semibold))
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("重複相片").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                Text("\(store.visibleGroups.count) 組 · 已選 \(store.selectedIds.count) 張")
                    .font(.system(size: 12)).foregroundStyle(Theme.subText)
            }
        }
    }

    private var sourceTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PhotoSource.allCases) { source in
                    chip(title: "\(source.rawValue) \(store.sourceCount(source))",
                         selected: store.activeSource == source) { store.setSource(source) }
                }
            }
        }
    }

    private var typeFilterRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("篩選重複類型").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.subText)
            HStack(spacing: 8) {
                ForEach(DuplicateTypeFilter.allCases) { filter in
                    chip(title: "\(filter.rawValue)（\(store.typeCount(filter)) 組）",
                         selected: store.typeFilter == filter) { store.setTypeFilter(filter) }
                }
            }
        }
    }

    private var similarityRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("相似程度").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.subText)
                Spacer()
                Text(store.similarity == 0 ? "淨係一樣" : "\(store.similarity)").font(.system(size: 13)).foregroundStyle(Theme.subText)
            }
            HStack {
                Text("好嚴格").font(.system(size: 11)).foregroundStyle(Theme.subText)
                Slider(value: Binding(get: { Double(store.similarity) },
                                      set: { store.setSimilarity(Int($0.rounded())) }), in: 0...15, step: 1)
                Text("好寬鬆").font(.system(size: 11)).foregroundStyle(Theme.subText)
            }
        }.padding(14)
        .clayCard()
    }

    private var yearMonthRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.scannedYears, id: \.self) { year in
                        chip(title: "\(String(year)) 年", selected: store.selectedYears.contains(year)) {
                            store.toggleYear(year, inResults: true)
                        }
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(1...12, id: \.self) { month in
                        chip(title: "\(month) 月", selected: store.selectedMonths.contains(month)) {
                            store.toggleMonth(month, inResults: true)
                        }
                    }
                }
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(store.isAllSuggestedSelected ? "取消建議選擇" : "建議選擇") { store.toggleSuggestedSelection() }
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button("全部取消選擇") { store.clearSelection() }.font(.system(size: 14, weight: .semibold))
            Button("還原相片") { store.openRestoreSheet() }.font(.system(size: 14, weight: .semibold))
        }
    }

    private func groupCard(idx: Int, group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("第 \(idx + 1) 組").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                Text(group.isExact ? "完全一樣" : "相似")
                    .font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(group.isExact ? Theme.steel.opacity(0.16) : Theme.sand.opacity(0.28), in: Capsule())
                    .foregroundStyle(group.isExact ? Theme.steel : Theme.text)
                Spacer()
                Text("\(group.items.count) 張").font(.system(size: 12)).foregroundStyle(Theme.subText)
            }
            groupPhotos(group)
            HStack {
                Text(group.items.first?.photo.source.label ?? "")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.subText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.white.opacity(0.75), in: Capsule())
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<min(store.visibleGroups.count, 6), id: \.self) { dot in
                        Circle().fill(dot == min(idx, 5) ? Theme.steel : Theme.slate.opacity(0.35))
                            .frame(width: 6, height: 6)
                    }
                }
                Text("\(idx + 1)/\(store.visibleGroups.count)")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.subText)
            }
        }.padding(14)
        .clayCard(idx % 2 == 0 ? Theme.tintBlue : Theme.tintSage, radius: 26)
    }

    @ViewBuilder
    private func groupPhotos(_ group: DuplicateGroup) -> some View {
        let items = group.items
        if items.count == 2 {
            HStack(spacing: 8) {
                photoCell(items[0], height: 200)
                photoCell(items[1], height: 200)
            }
        } else if items.count >= 3 {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    photoCell(items[0], height: 216)
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 8) {
                        photoCell(items[1], height: 104)
                        photoCell(items[2], height: 104)
                    }
                    .frame(maxWidth: .infinity)
                }
                if items.count > 3 {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(Array(items.dropFirst(3))) { item in photoCell(item, height: 104) }
                    }
                }
            }
        } else if let only = items.first {
            photoCell(only, height: 216)
        }
    }

    private func photoCell(_ item: DuplicateGroupItem, height: CGFloat) -> some View {
        let selected = store.selectedIds.contains(item.id)
        return ZStack(alignment: .topTrailing) {
            PhotoThumbnailView(photo: item.photo)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(selected ? Theme.steel : Color.clear, lineWidth: 3.5))
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.role.label)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                        Text(item.photo.source.label)
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        if !item.photo.item.filename.isEmpty {
                            Text(item.photo.item.filename)
                                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(6)
                }
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 26))
                .foregroundStyle(selected ? Theme.steel : .white)
                .background(Circle().fill(selected ? Color.white : Color.black.opacity(0.18)))
                .shadow(radius: 2).padding(6)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.toggleCardSelection(item.id) }
    }

    private var nonDuplicatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { store.showNonDuplicates.toggle() } label: {
                HStack {
                    Text("冇重複嘅相（\(store.nonDuplicatePhotos.count) 張）").font(.system(size: 16, weight: .bold))
                    Spacer()
                    Text(store.showNonDuplicates ? "收起" : "展開睇").font(.system(size: 14, weight: .semibold))
                    Image(systemName: store.showNonDuplicates ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                }.foregroundStyle(Theme.text)
            }.buttonStyle(.plain)
            if store.showNonDuplicates {
                if store.nonDuplicatePhotos.isEmpty {
                    Text("呢個來源冇「冇重複」嘅相。").font(.system(size: 13)).foregroundStyle(Theme.subText)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(store.nonDuplicatePhotos) { photo in
                            VStack(spacing: 4) {
                                PhotoThumbnailView(photo: photo)
                                    .aspectRatio(1, contentMode: .fill)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Text(photo.source.label).font(.system(size: 10)).foregroundStyle(Theme.subText).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }.padding(14)
        .clayCard()
    }

    private var deleteBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("已選 \(store.selectedIds.count) 張").font(.system(size: 16, weight: .bold))
                Text(store.backupFolderName.map { "備份去 \($0)" } ?? "第一次要揀 Backup folder")
                    .font(.system(size: 11)).foregroundStyle(Theme.subText).lineLimit(1)
            }
            Spacer()
            Button { Task { await store.deleteSelectedWithBackup() } } label: {
                Label("備份後刪除", systemImage: "trash.fill")
                    .font(.system(size: 16, weight: .bold))
                    .padding(.horizontal, 18).frame(height: 52)
                    .background(store.selectedIds.isEmpty ? Color(uiColor: .systemGray4) : Theme.brick,
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .foregroundStyle(.white)
            }.disabled(store.selectedIds.isEmpty).buttonStyle(.plain)
        }
        .padding(14)
        .clayCard(radius: 28)
        .padding(.horizontal, 16).padding(.bottom, 10)
        .onAppear { store.refreshBackupFolderName() }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(selected ? Theme.steel : Color.white, in: Capsule())
                .shadow(color: Theme.slate.opacity(0.14), radius: 5, x: 0, y: 2)
                .foregroundStyle(selected ? .white : .primary)
        }.buttonStyle(.plain)
    }
}

struct PhotoThumbnailView: View {
    let photo: ScannedPhoto
    @State private var image: UIImage? = nil
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Theme.chipBg
                    .overlay(Image(systemName: "photo").foregroundStyle(Theme.subText))
            }
        }
        .clipped()
        .task(id: photo.id) { await load() }
    }
    private func load() async {
        if let url = photo.item.fileURL {
            image = UIImage(contentsOfFile: url.path)
            return
        }
        guard let asset = photo.item.asset else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: 300, height: 300),
            contentMode: .aspectFill, options: options) { img, _ in
            if let img { image = img }
        }
    }
}

