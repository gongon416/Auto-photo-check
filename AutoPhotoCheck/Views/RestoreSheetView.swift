import SwiftUI

struct RestoreSheetView: View {
    @ObservedObject var store: PhotoStore

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.backupItems.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "tray")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary)
                        Text("「Duplicate Backup」暫時冇相片")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(store.backupItems) { item in
                                let isSelected = store.selectedBackupIds.contains(item.id)
                                Button {
                                    store.toggleBackupSelection(item.id)
                                } label: {
                                    GeometryReader { geo in
                                        ZStack(alignment: .bottom) {
                                            AssetThumbnailView(
                                                asset: item.asset,
                                                service: store.service,
                                                targetSize: CGSize(width: 260, height: 260)
                                            )
                                            .frame(width: geo.size.width, height: geo.size.height)

                                            Text(isSelected ? "已選" : "未選")
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 4)
                                                .background(isSelected ? Color.accentColor.opacity(0.92) : Color.black.opacity(0.58))
                                        }
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        store.toggleAllBackupSelection()
                    } label: {
                        Text(store.selectedBackupIds.count == store.backupItems.count && !store.backupItems.isEmpty ? "全不選" : "全選")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(height: 46)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(Color.primary)
                    }
                    .disabled(store.backupItems.isEmpty)
                    .buttonStyle(.plain)

                    Button {
                        Task { await store.restoreSelectedBackupItems() }
                    } label: {
                        Text("還原已選 \(store.selectedBackupIds.count) 張")
                            .font(.system(size: 15.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(
                                store.selectedBackupIds.isEmpty ? Color(uiColor: .systemGray4) : Color.accentColor,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .foregroundStyle(store.selectedBackupIds.isEmpty ? Color(uiColor: .systemGray) : Color.white)
                    }
                    .disabled(store.selectedBackupIds.isEmpty)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
                .overlay(alignment: .top) { Divider() }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("還原相片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("關閉") {
                        store.showRestoreSheet = false
                    }
                }
            }
        }
    }
}
