import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            Tab("Overview", systemImage: "rectangle.3.group") {
               HomeView()
            }
            Tab("Inventory", systemImage: "shippingbox") {
               InventoryView()
            }
            Tab("Archive", systemImage: "archivebox") {
                ArchiveView()
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(InventorySummaryStore())
}
