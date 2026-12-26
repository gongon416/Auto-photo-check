import SwiftUI

struct ContentView: View {
    @ObservedObject var store: PhotoStore

    var body: some View {
        ZStack {
            Group {
                switch store.screen {
                case .dateSelection:
                    DateSelectionView(store: store)
                case .results:
                    ResultsView(store: store)
                }
            }

            // Busy progress overlay (scan / backup / delete / restore)
            if store.isBusy {
                ZStack {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()

                    VStack(spacing: 14) {
                        ProgressView(value: store.busyProgress, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(.accentColor)
                            .frame(width: 220)

                        Text(store.busyTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .multilineTextAlignment(.center)

                        if store.busyTitle.hasPrefix("掃描中") {
                            Button("停止") {
                                store.cancelActiveTask()
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(radius: 16)
                }
                .transition(.opacity)
            }

            // Toast notification
            if let message = store.toastMessage {
                VStack {
                    Spacer()
                    Text(message)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.86), in: Capsule())
                        .padding(.bottom, 86)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: store.isBusy)
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .sheet(isPresented: $store.showRestoreSheet) {
            RestoreSheetView(store: store)
        }
        .alert("提示", isPresented: Binding(
            get: { store.alertMessage != nil },
            set: { if !$0 { store.alertMessage = nil } }
        )) {
            Button("好", role: .cancel) {
                store.alertMessage = nil
            }
        } message: {
            Text(store.alertMessage ?? "")
        }
        .task {
            await store.onLaunch()
        }
    }
}
