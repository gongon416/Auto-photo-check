import SwiftUI

struct RestoreSheetView: View {
    @ObservedObject var store: PhotoStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.backupItems.isEmpty {
                    emptyView
                } else {
                    listView
                }
                footerView
            }
            .navigationTitle("還原相片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(Theme.subText)
            Text("Backup folder 係空嘅")
                .font(.system(size: 16, weight: .bold))
            Text("刪咗嘅相會備份喺呢度。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.subText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listView: some View {
        List {
            ForEach(store.backupItems) { item in
                rowView(item)
            }
        }
        .listStyle(.plain)
    }

    private func rowView(_ item: BackupItem) -> some View {
        let selected: Bool = store.selectedBackupIds.contains(item.id)
        return HStack(spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundStyle(selected ? Theme.steel : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.fileName)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(originText(item))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.subText)
                    .lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture { store.toggleBackupSelection(item.id) }
    }

    private func originText(_ item: BackupItem) -> String {
        if item.originKind == "folder" {
            return "原本：" + item.originalPath
        }
        if item.originName.isEmpty {
            return "原本：相簿"
        }
        return "原本：相簿 · " + item.originName
    }

    private var allSelected: Bool {
        !store.backupItems.isEmpty && store.selectedBackupIds.count == store.backupItems.count
    }

    private var footerView: some View {
        VStack(spacing: 10) {
            Button(allSelected ? "取消全選" : "全選") {
                store.toggleAllBackupSelection()
            }
            .font(.system(size: 14, weight: .semibold))

            Button {
                Task { await store.restoreSelectedBackupItems() }
            } label: {
                Text("還原已揀（\(store.selectedBackupIds.count) 張）")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        store.selectedBackupIds.isEmpty ? Color(uiColor: .systemGray4) : Theme.steel,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .foregroundStyle(.white)
            }
            .disabled(store.selectedBackupIds.isEmpty)
            .buttonStyle(.plain)
        }
        .padding(16)
    }
}
