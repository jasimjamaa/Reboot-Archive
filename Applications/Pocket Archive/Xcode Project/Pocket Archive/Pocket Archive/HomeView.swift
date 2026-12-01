import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var inventory: InventorySummaryStore

    var body: some View {
        List {
            Section("Listings") {
                HStack {
                    Label("Active", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Text(metricText(inventory.summary?.activeListings))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Label("Inactive", systemImage: "pause.circle.fill")
                    Spacer()
                    Text(metricText(inventory.summary?.inactiveListings))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Label("Archived", systemImage: "archivebox.fill")
                    Spacer()
                    Text(metricText(inventory.summary?.archivedListings))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Label("Active Stock", systemImage: "sterlingsign.circle.fill")
                    Spacer()
                    Text(stockTotalText)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task {
            await inventory.refresh()
        }
        .refreshable {
            await inventory.refresh()
        }
    }

    private var stockTotalText: String {
        guard let stockTotal = inventory.summary?.stockTotal else {
            return inventory.isLoading ? "Loading…" : "Unavailable"
        }
        return stockTotal.formatted(.currency(code: "GBP"))
    }

    private func metricText(_ value: Int?) -> String {
        guard let value else {
            return inventory.isLoading ? "Loading…" : "Unavailable"
        }
        return value.description
    }
}

#Preview {
    HomeView()
        .environmentObject(InventorySummaryStore())
}
