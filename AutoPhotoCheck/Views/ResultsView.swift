import SwiftUI
import Photos

struct ResultsView: View {
    @ObservedObject var store: PhotoStore

    private let cardColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    topHeader
                    filterSection
                    selectionSection
                    groupsSection
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 22)
            }

            bottomActionBar
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var topHeader: some View {
        HStack {
            Text("Auto Photo Check")
                .font(.system(size: 20, weight: .bold))
            Spacer()
            Text("\(store.visibleFilteredCount) 張 · \(store.groups.count) 組")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Section 1: Filter section FIRST

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("篩選")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)

            // Year multi-select chips
            if !store.scannedYears.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(store.scannedYears, id: \.self) { year in
                            let isSelected = store.selectedYears.contains(year)
                            Button {
                                store.toggleYear(year, inResults: true)
                            } label: {
                                Text("\(String(year)) 年")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 11)
                                    .frame(height: 30)
                                    .background(
                                        isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Month 1-12 multi-select chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(1...12, id: \.self) { month in
                        let isSelected = store.selectedMonths.contains(month)
                        Button {
                            store.toggleMonth(month, inResults: true)
                        } label: {
                            Text("\(month) 月")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(
                                    isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                                    in: Capsule()
                                )
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Source filter: 全部 / Screenshot / WhatsApp / Signal
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                ForEach(PhotoSource.allCases) { src in
                    let isSelected = store.activeSource == src
                    Button {
                        store.setSource(src)
                    } label: {
                        HStack(spacing: 4) {
                            Text(src.rawValue)
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("\(store.sourceCount(src))")
                                .font(.system(size: 11.5, weight: .medium))
                                .opacity(isSelected ? 0.88 : 0.6)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Similarity slider (default 0)
            VStack(spacing: 4) {
                HStack {
                    Text("相似度")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(store.similarity)")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
                Slider(
                    value: Binding(
                        get: { Double(store.similarity) },
                        set: { store.setSimilarity(Int($0.rounded())) }
                    ),
                    in: 0...15,
                    step: 1
                )
                .tint(.accentColor)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Section 2: Selection section SECOND (no delete button, no manual-select button)

    private var selectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("選擇")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    store.toggleSuggestedSelection()
                } label: {
                    Text("建議選擇")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            store.isAllSuggestedSelected
                                ? Color.accentColor.opacity(0.14)
                                : Color(uiColor: .tertiarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    store.isAllSuggestedSelected
                                        ? Color.accentColor.opacity(0.45)
                                        : Color(uiColor: .separator).opacity(0.35),
                                    lineWidth: 1
                                )
                        )
                        .foregroundStyle(store.isAllSuggestedSelected ? Color.accentColor : Color.primary)
                }
                .disabled(!store.hasAnySuggestedDelete)
                .buttonStyle(.plain)

                Button {
                    store.clearSelection()
                } label: {
                    Text("全部取消選擇")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 1)
                        )
                        .foregroundStyle(Color.primary)
                }
                .disabled(store.selectedIds.isEmpty)
                .buttonStyle(.plain)

                Button {
                    Task { await store.backToAlbumSelection() }
                } label: {
                    Text("返回相簿")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 1)
                        )
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Duplicate Groups

    @ViewBuilder
    private var groupsSection: some View {
        if store.groups.isEmpty {
            VStack(spacing: 6) {
                Text("搵唔到重複相片")
                    .font(.system(size: 16, weight: .bold))
                Text(store.similarity == 0 ? "試下調高相似度" : "目前篩選條件下冇重複群組")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            LazyVStack(spacing: 12) {
                ForEach(store.groups) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("第 \(group.index) 組 · \(group.items.count) 張")
                                .font(.system(size: 14, weight: .bold))
                            Spacer()
                            Text(group.isExact ? "完全相同" : "相似相片")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: Capsule())
                        }

                        LazyVGrid(columns: cardColumns, spacing: 10) {
                            ForEach(group.items) { item in
                                PhotoCardView(
                                    asset: item.photo.asset,
                                    service: store.service,
                                    role: item.role,
                                    isSelected: store.selectedIds.contains(item.id)
                                ) {
                                    store.toggleCardSelection(item.id)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    // MARK: - Bottom Bar (Bottom-left 「刪除 X 張」 with NO small text beside it)

    private var bottomActionBar: some View {
        let count = store.selectedIds.count
        return HStack {
            Button {
                Task { await store.deleteSelectedWithBackup() }
            } label: {
                Text("刪除 \(count) 張")
                    .font(.system(size: 16.5, weight: .bold))
                    .frame(minWidth: 140)
                    .frame(height: 48)
                    .padding(.horizontal, 12)
                    .background(count > 0 ? Color.red : Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .foregroundStyle(count > 0 ? Color.white : Color(uiColor: .systemGray))
            }
            .disabled(count == 0 || store.isBusy)
            .buttonStyle(.plain)

            Spacer()

            Button {
                store.openRestoreSheet()
            } label: {
                Text("還原相片")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(uiColor: .separator).opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(Color.primary)
            }
            .disabled(store.isBusy)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }
}

private struct PhotoCardView: View {
    let asset: PHAsset
    let service: PhotoLibraryService
    let role: DuplicateRole
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            GeometryReader { geo in
                ZStack {
                    AssetThumbnailView(asset: asset, service: service)
                        .frame(width: geo.size.width, height: geo.size.height)

                    // STRICT: top label only 「建議刪除」 or 「建議保留」
                    // STRICT: bottom label only 「已選」 or 「未選」
                    VStack {
                        Text(role.label)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(role == .delete ? Color.red.opacity(0.86) : Color.green.opacity(0.84))

                        Spacer()

                        Text(isSelected ? "已選" : "未選")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(isSelected ? Color.accentColor.opacity(0.92) : Color.black.opacity(0.60))
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
            )
        }
        .buttonStyle(.plain)
    }
}
