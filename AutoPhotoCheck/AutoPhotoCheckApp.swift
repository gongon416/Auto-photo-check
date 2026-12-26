import SwiftUI

@main
struct AutoPhotoCheckApp: App {
    @StateObject private var store = PhotoStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}
