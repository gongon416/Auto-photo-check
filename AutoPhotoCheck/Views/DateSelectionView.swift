import SwiftUI
import Photos
import UIKit

struct DateSelectionView: View {
    @ObservedObject var store: PhotoStore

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
                        if store.isLoadingLibrary {
                            loadingCard
                        } else if store.allLibraryItems.isEmpty {
                            emptyLibraryCard
                        } else {
                            if store.hasSavedResults {
                                savedResultsButton
                            }
                            albumsSection
                            yearsSection
                            monthsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
                VStack(spacing: 12) {
                    confirmScanButton
                    bottomBar
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .background(.ultraThinMaterial)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var headerView: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Auto Photo Check")
                .font(.system(size: 24, weight: .bold))
            Spacer()
            if !store.allLibraryItems.isEmpty {
                Text("共 \(store.allLibraryItems.count) 張")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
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
            .background(Color.green, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("相簿 / Folder")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    albumChip(title: "全部相片", count: store.allLibraryItems.count, isSelected: store.selectedAlbumID == nil) {
                        store.selectAlbum(nil)
                    }
                    ForEach(store.availableAlbums) { album in
                        albumChip(title: album.title, count: album.count, isSelected: store.selectedAlbumID == album.id) {
                            store.selectAlbum(album.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var loadingCard: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("讀取相簿中…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var emptyLibraryCard: some View {
        VStack(spacing: 8) {
            Text("相簿暫時冇相片")
                .font(.system(size: 17, weight: .bold))
            if store.authStatus == .limited {
                Text("你只授權咗部分相片，可以喺設定開放更多。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var yearsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("年份")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.secondary)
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
                            isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var monthsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("月份")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.secondary)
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
                            isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                .background(count > 0 ? Color.accentColor : Color(uiColor: .systemGray4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(uiColor: .separator).opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(Color.primary)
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
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 46))
                .foregroundStyle(.secondary)
            Text("需要相簿讀取同寫入權限")
                .font(.system(size: 20, weight: .bold))
            Text("請喺 iOS 設定允許「所有相片」權限，先可以掃描、備份同整理重複相片。")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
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
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
