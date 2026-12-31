
import SwiftUI

enum Theme {
    static let bg = Color(red: 0.937, green: 0.941, blue: 0.949)
    static let card = Color.white
    static let chipBg = Color(red: 0.902, green: 0.922, blue: 0.945)
    static let steel = Color(red: 0.290, green: 0.435, blue: 0.647)
    static let sage = Color(red: 0.369, green: 0.588, blue: 0.541)
    static let sand = Color(red: 0.851, green: 0.706, blue: 0.357)
    static let slate = Color(red: 0.486, green: 0.529, blue: 0.580)
    static let text = Color(red: 0.247, green: 0.290, blue: 0.337)
    static let subText = Color(red: 0.486, green: 0.529, blue: 0.580)
    static let tintBlue = Color(red: 0.863, green: 0.906, blue: 0.941)
    static let tintSage = Color(red: 0.867, green: 0.918, blue: 0.890)
    static let brick = Color(red: 0.710, green: 0.396, blue: 0.302)
}

extension View {
    func clayCard(_ fill: Color = Theme.card, radius: CGFloat = 24) -> some View {
        self.background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(0.65), lineWidth: 1.5))
            .shadow(color: Theme.slate.opacity(0.18), radius: 10, x: 0, y: 5)
    }
}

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
                    ProgressView(value: store.busyProgress).tint(Theme.steel)
                        .frame(width: 220)
                    Text(store.busyTitle).font(.system(size: 15, weight: .semibold))
                        .multilineTextAlignment(.center)
                    Button("停止") { store.cancelActiveTask() }
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(24)
                .clayCard(radius: 28)
                .padding(.horizontal, 40)
            }
            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    Text(toast).font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Theme.text.opacity(0.92), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 90)
                }
            }
        }
        .tint(Theme.steel)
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
