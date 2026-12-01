import QuickLook
import SwiftUI
import UIKit

struct InventoryView: View {
    @EnvironmentObject private var inventory: InventorySummaryStore

    private var listings: [ArchiveListing] {
        inventory.listings.filter { !$0.isArchived }
    }

    var body: some View {
        NavigationView {
            List {
                if inventory.isLoading && listings.isEmpty {
                    ProgressView("Loading inventory…")
                }

                ForEach(listings) { listing in
                    NavigationLink(destination: ListingView(listing: listing)) {
                        Label(listing.productID, systemImage: symbol(for: listing))
                    }
                }
            }
            .navigationTitle("Inventory")
        }
        .task { await inventory.refresh() }
        .refreshable { await inventory.refresh() }
    }
}

struct ListingView: View {
    let listing: ArchiveListing

    var body: some View {
        ListingDetailView(listing: listing, showsSoldDate: false)
            .navigationTitle(listing.productID)
    }
}

struct ListingDetailView: View {
    let listing: ArchiveListing
    let showsSoldDate: Bool

    var body: some View {
        List {
            HStack {
                ListingImage(url: listing.coverURL, size: 100, cornerRadius: 15)
                Text(listing.title)
                    .font(.headline)
                    .padding()
            }
            .padding()

            Section("Details:") {
                DetailRow(label: "Asset ID", value: listing.productID)
                HStack {
                    Text("Status")
                    Spacer()
                    Text(showsSoldDate ? "Archived" : listing.statusText)
                        .foregroundStyle(showsSoldDate ? .orange : (listing.isActive ? .green : .red))
                }
                if showsSoldDate {
                    DetailRow(label: "Date Sold", value: listing.dateSold ?? "Not recorded")
                }
                DetailRow(label: "Price", value: listing.priceText)
                DetailRow(label: "Category", value: listing.category)
                DetailRow(label: "Device Series", value: listing.deviceSeries)
                DetailRow(label: "Condition", value: listing.condition)
                if let storage = nonEmpty(listing.storage) {
                    DetailRow(label: "Storage", value: storage)
                }
                if let ram = nonEmpty(listing.ram) {
                    DetailRow(label: "RAM", value: ram)
                }
                if !showsSoldDate, let eBayURL = listing.eBayURL {
                    Link(destination: eBayURL) {
                        DetailRow(label: "Link", value: "Open listing")
                    }
                }
                if let reportURL = listing.reportURL {
                    ReportPreviewButton(url: reportURL)
                }
            }

            if !listing.imageURLs.isEmpty {
                Section("Images") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(listing.imageURLs, id: \.self) { imageURL in
                                ImagePreviewButton(url: imageURL)
                            }
                        }
                    }
                }
            }

            Section("Description") {
                Text(listing.description)
            }
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

private struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}

struct ListingImage: View {
    let url: URL?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ProgressView()
                }
            } else {
                Image(systemName: "photo")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding()
            }
        }
        .frame(width: size, height: size)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

struct ReportPreviewButton: View {
    let url: URL
    @State private var localURL: URL?
    @State private var isLoading = false
    @State private var isShowingReport = false

    var body: some View {
        HStack {
            Text("Device Report")
            Spacer()
            Button(isLoading ? "Loading…" : "PDF") {
                Task { await downloadReport() }
            }
            .disabled(isLoading)
            .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $isShowingReport) {
            if let localURL {
                QuickLookSheet(url: localURL)
            }
        }
    }

    private func downloadReport() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let destination = FileManager.default.temporaryDirectory.appending(path: url.lastPathComponent)
            try data.write(to: destination, options: .atomic)
            localURL = destination
            isShowingReport = true
        } catch {
            return
        }
    }
}

private struct ImagePreviewButton: View {
    let url: URL
    @State private var localURL: URL?
    @State private var isLoading = false
    @State private var isShowingPreview = false

    var body: some View {
        Button {
            Task { await downloadImage() }
        } label: {
            ListingImage(url: url, size: 75, cornerRadius: 5)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .sheet(isPresented: $isShowingPreview) {
            if let localURL {
                QuickLookSheet(url: localURL)
            }
        }
    }

    private func downloadImage() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let destination = FileManager.default.temporaryDirectory.appending(path: url.lastPathComponent)
            try data.write(to: destination, options: .atomic)
            localURL = destination
            isShowingPreview = true
        } catch {
            return
        }
    }
}

private struct QuickLookSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QuickLookPreview(url: url)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

private struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

func symbol(for listing: ArchiveListing) -> String {
    let category = listing.category.lowercased()
    let series = listing.deviceSeries.lowercased()

    if series == "ipod" && category == "music" { return "ipod" }
    if category == "desktop" { return "macpro.gen1" }
    if category == "accessories" { return "earpods" }
    if series == "iphone" { return "iphone.gen2" }
    if category == "portable" && series == "mac" { return "macbook.gen1" }
    if category == "portable" && series == "ipod" { return "ipodtouch" }
    if series == "ipod" { return "ipad" }
    return "bag.badge.questionmark"
}

#Preview {
    InventoryView()
        .environmentObject(InventorySummaryStore())
}
