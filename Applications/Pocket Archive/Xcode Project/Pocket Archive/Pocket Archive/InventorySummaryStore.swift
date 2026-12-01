import Combine
import Foundation

private struct RemoteCatalog: Decodable {
    let listings: [CatalogListing]

    enum CodingKeys: String, CodingKey {
        case listings = "Listings"
    }
}

private struct CatalogListing: Decodable {
    let productID: String

    enum CodingKeys: String, CodingKey {
        case productID = "Product ID"
    }
}

struct ArchiveListing: Decodable, Identifiable {
    let title: String
    let productID: String
    let category: String
    let deviceSeries: String
    let condition: String
    let description: String
    let coverImage: String?
    let additionalImages: [String]
    let storage: String?
    let ram: String?
    let price: Double?
    let eBayLink: String?
    let reportFilename: String?
    let isActive: Bool
    let isArchived: Bool
    let dateSold: String?

    var id: String { productID }
    var priceText: String { price?.formatted(.currency(code: "GBP")) ?? "—" }
    var statusText: String { isActive ? "Active" : "Inactive" }
    var coverURL: URL? { mediaURL(for: coverImage) }
    var imageURLs: [URL] { additionalImages.compactMap(mediaURL(for:)) }
    var reportURL: URL? { mediaURL(for: reportFilename) }
    var eBayURL: URL? { eBayLink.flatMap(URL.init(string:)) }

    func mediaURL(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        return InventorySummaryStore.repositoryURL
            .appending(path: "inventory/\(productID)")
            .appending(path: filename)
    }

    enum CodingKeys: String, CodingKey {
        case title = "Title"
        case productID = "Product ID"
        case category = "Category"
        case deviceSeries = "Device Series"
        case condition = "Condition"
        case description = "Description"
        case coverImage = "Cover image"
        case additionalImages = "Additional images"
        case storage = "Storage (optional value)"
        case ram = "RAM (optional value)"
        case price = "Price (in GBP)"
        case eBayLink = "eBay link"
        case reportFilename = "Condition report PDF (optional value)"
        case isActive = "Active"
        case isArchived = "Archived"
        case dateSold = "Date sold"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Untitled listing"
        productID = try container.decodeIfPresent(String.self, forKey: .productID) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "—"
        deviceSeries = try container.decodeIfPresent(String.self, forKey: .deviceSeries) ?? "—"
        condition = try container.decodeIfPresent(String.self, forKey: .condition) ?? "—"
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? "—"
        coverImage = try container.decodeIfPresent(String.self, forKey: .coverImage)
        additionalImages = try container.decodeIfPresent([String].self, forKey: .additionalImages) ?? []
        storage = try container.decodeIfPresent(String.self, forKey: .storage)
        ram = try container.decodeIfPresent(String.self, forKey: .ram)
        price = try container.decodeIfPresent(Double.self, forKey: .price)
        eBayLink = try container.decodeIfPresent(String.self, forKey: .eBayLink)
        reportFilename = try container.decodeIfPresent(String.self, forKey: .reportFilename)
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? false
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        dateSold = try container.decodeIfPresent(String.self, forKey: .dateSold)
    }
}

struct InventorySummary: Equatable {
    let activeListings: Int
    let inactiveListings: Int
    let archivedListings: Int
    let stockTotal: Double

    init(listings: [ArchiveListing]) {
        activeListings = listings.filter { $0.isActive && !$0.isArchived }.count
        inactiveListings = listings.filter { !$0.isActive && !$0.isArchived }.count
        archivedListings = listings.filter(\.isArchived).count
        stockTotal = listings.filter { $0.isActive && !$0.isArchived }.reduce(0) { $0 + ($1.price ?? 0) }
    }
}

@MainActor
final class InventorySummaryStore: ObservableObject {
    static let repositoryURL = URL(string: "https://raw.githubusercontent.com/jasimjamaa/Reboot-Archive/main")!

    @Published private(set) var summary: InventorySummary?
    @Published private(set) var listings: [ArchiveListing] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let catalog = try await load(RemoteCatalog.self, from: Self.repositoryURL.appending(path: "inventory/catalog.json"))
            var loadedListings: [ArchiveListing] = []
            for catalogListing in catalog.listings {
                let url = Self.repositoryURL.appending(path: "inventory/\(catalogListing.productID)/listing.json")
                loadedListings.append(try await load(ArchiveListing.self, from: url))
            }
            listings = loadedListings
            summary = InventorySummary(listings: loadedListings)
        } catch {
            errorMessage = "Could not load the inventory."
        }
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let response = response as? HTTPURLResponse,
              (200...299).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(type, from: data)
    }
}
