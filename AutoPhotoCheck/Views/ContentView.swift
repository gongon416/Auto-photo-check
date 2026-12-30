
import SwiftUI

struct ContentView: View {
    @StateObject private var store = PhotoStore()
    var body: some View {
        ZStack {
            Group {
                if store.screen == .results {
                    ResultsView(store: store)
                } else {
                    DateSelectionView(store: store)
                }
            }
            if store.isBusy {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: 14) {
                    ProgressView(value: store.busyProgress)
                        .frame(width: 220)
                    Text(store.busyTitle).font(.system(size: 15, weight: .semibold))
                        .multilineTextAlignment(.center)
                    Button("停止") { store.cancelActiveTask() }
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(24)
                .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 40)
            }
            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    Text(toast).font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color.black.opacity(0.82), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 90)
                }
            }
        }
        .task { await store.onLaunch() }
        .alert("提示", isPresented: Binding(
            get: { store.alertMessage != nil },
            set: { if !$0 { store.alertMessage = nil } })) {
            Button("好", role: .cancel) { store.alertMessage = nil }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }
}
