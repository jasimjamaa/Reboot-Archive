import SwiftUI

@main struct MyApp: App {
    @StateObject private var inventory = InventorySummaryStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(inventory)
        }
    }
}
