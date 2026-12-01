import SwiftUI

struct ArchiveView: View {
    @EnvironmentObject private var inventory: InventorySummaryStore

    private var listings: [ArchiveListing] {
        inventory.listings.filter(\.isArchived)
    }

    var body: some View {
        NavigationView {
            List {
                if inventory.isLoading && listings.isEmpty {
                    ProgressView("Loading archive…")
                }

                ForEach(listings) { listing in
                    NavigationLink(destination: ArchivedListingView(listing: listing)) {
                        Label(listing.productID, systemImage: symbol(for: listing))
                    }
                }
            }
            .navigationTitle("Archive")
        }
        .task { await inventory.refresh() }
        .refreshable { await inventory.refresh() }
    }
}

struct ArchivedListingView: View {
    let listing: ArchiveListing

    var body: some View {
        ListingDetailView(listing: listing, showsSoldDate: true)
            .navigationTitle(listing.productID)
    }
}

#Preview {
    ArchiveView()
        .environmentObject(InventorySummaryStore())
}
