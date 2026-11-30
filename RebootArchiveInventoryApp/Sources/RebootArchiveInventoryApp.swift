import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@main
struct RebootArchiveInventoryApp: App {
    @StateObject private var store = InventoryStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Reboot Archive Inventory", id: "inventory") { ContentView().environmentObject(store) }
            .defaultSize(width: 1180, height: 760)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Listing") { store.beginCreate() }
                        .keyboardShortcut("n", modifiers: [.command])
                }
                CommandGroup(after: .toolbar) {
                    Button("New Tab") { openInventoryTab() }
                    .keyboardShortcut("t", modifiers: [.command])
                }
                CommandGroup(after: .windowArrangement) {
                    Button("New Window") { openWindow(id: "inventory") }
                        .keyboardShortcut("n", modifiers: [.command, .shift])
                }
                CommandMenu("Inventory") {
                    Button("Edit Selected Listing") {
                        if let id = store.selectedListingID { store.open(id) }
                    }
                    .keyboardShortcut("e", modifiers: [.command])
                    .disabled(store.selectedListingID == nil)
                    Button("Preview Selected Listing") {
                        if let id = store.selectedListingID { store.preview(id) }
                    }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(store.selectedListingID == nil)
                    Button("Toggle Selected Listing Visibility") { store.toggleSelectedListingVisibility() }
                        .keyboardShortcut("v", modifiers: [.command, .shift])
                        .disabled(store.selectedListingID == nil)
                    Divider()
                    Button("Regenerate Website…") { store.showRegenerateConfirmation = true }
                        .keyboardShortcut("r", modifiers: [.command])
                    Button("Regenerate Selected Listing") {
                        if let id = store.selectedListingID { Task { await store.publish(id) } }
                    }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(store.selectedListingID == nil)
                    Divider()
                    Button("Open Logs") { openWindow(id: "logs") }
                        .keyboardShortcut("l", modifiers: [.command])
                    Button("Focus Inventory Search") {
                        NotificationCenter.default.post(name: .focusInventorySearch, object: nil)
                    }
                    .keyboardShortcut("f", modifiers: [.command])
                }
                CommandMenu("Navigate") {
                    Button("Overview") { store.selectedSection = .overview }
                        .keyboardShortcut("1", modifiers: [.command])
                    Button("Inventory") { store.selectedSection = .inventory }
                        .keyboardShortcut("2", modifiers: [.command])
                    Button("Add Product") { store.selectedSection = .add }
                        .keyboardShortcut("3", modifiers: [.command])
                    Button("Archive") { store.selectedSection = .archive }
                        .keyboardShortcut("4", modifiers: [.command])
                }
            }
        Settings {
            SettingsView()
                .environmentObject(store)
        }
        Window("Logs", id: "logs") {
            LogsView().environmentObject(store)
        }
        .defaultSize(width: 620, height: 420)
    }

    private func openInventoryTab() {
        guard let currentWindow = NSApp.keyWindow else {
            openWindow(id: "inventory")
            return
        }
        let existingWindowNumbers = Set(NSApp.windows.map(\.windowNumber))
        openWindow(id: "inventory")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            guard let newWindow = NSApp.windows.first(where: {
                !existingWindowNumbers.contains($0.windowNumber)
            }) else {
                return
            }
            currentWindow.tabbingMode = .preferred
            newWindow.tabbingMode = .preferred
            currentWindow.addTabbedWindow(newWindow, ordered: .above)
            newWindow.makeKeyAndOrderFront(nil)
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview", inventory = "Inventory", add = "Add Product", archive = "Archive"
    case audit = "Auditing", publishing = "Publishing"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "rectangle.grid.2x2"; case .inventory: "shippingbox"
        case .add: "plus.circle"; case .archive: "archivebox"; case .audit: "checklist"
        case .publishing: "arrow.up.doc"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: InventoryStore

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(AppSection.allCases, selection: $store.selectedSection) { item in
                    Label(item.rawValue, systemImage: item.symbol).tag(item)
                }
                if let activity = store.activity {
                    Button { store.showingProgress = true } label: {
                        VStack(alignment: .leading, spacing: 5) { HStack { ProgressView().controlSize(.small); Text(activity.title).lineLimit(1); Spacer(); Image(systemName: "chevron.up") }; ProgressView().progressViewStyle(.linear) }.font(.caption).padding(10)
                    }.buttonStyle(.plain).background(.quaternary)
                }
            }
            .navigationTitle("Reboot Archive")
        } detail: {
            Group {
                switch store.selectedSection ?? .overview {
                case .overview: OverviewView()
                case .inventory: InventoryView(showArchived: false)
                case .add: AddProductView()
                case .archive: InventoryView(showArchived: true)
                case .audit: AuditView()
                case .publishing: PublishingView()
                }
            }
            .frame(minWidth: 700, minHeight: 500)
        }
        .task { await store.reload() }
        .sheet(isPresented: $store.showEditor) { ListingEditor(listing: store.editorListing) }
        .sheet(isPresented: $store.showPushSheet) { GitPushSheet() }
        .sheet(isPresented: $store.showingProgress) { ProgressDetailsView() }
        .alert("Regenerate entire website?", isPresented: $store.showRegenerateConfirmation) {
            Button("Regenerate", role: .destructive) { Task { await store.publish() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This rebuilds every listing page and refreshes the collection and archive grids.")
        }
        .sheet(isPresented: Binding(get: { store.previewURL != nil }, set: { if !$0 { store.previewURL = nil } })) {
            if let url = store.previewURL { ListingPagePreview(pageURL: url, repositoryURL: store.repository) }
        }
        .alert("Inventory operation", isPresented: $store.showingMessage) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.message) }
    }
}

struct OverviewView: View {
    @EnvironmentObject private var store: InventoryStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Overview").font(.largeTitle.weight(.semibold))
                if let dashboard = store.dashboard {
                    HStack(spacing: 12) {
                        Metric(title: "Active", value: "\(dashboard.active)", symbol: "checkmark.circle")
                        Metric(title: "Inactive", value: "\(dashboard.inactive)", symbol: "pause.circle")
                        Metric(title: "Archived", value: "\(dashboard.archived)", symbol: "archivebox")
                        Metric(title: "Active stock", value: dashboard.activeStockValue, symbol: "sterlingsign.circle")
                    }
                    GroupBox("Attention") {
                        HStack { Label("\(dashboard.withoutPhotos) without photography", systemImage: "photo"); Spacer(); Label("\(dashboard.incomplete) incomplete", systemImage: "exclamationmark.triangle") }
                        .padding(.vertical, 4)
                    }
                    GroupBox("Recent inventory") {
                        ForEach(dashboard.recent.prefix(6)) { listing in
                            HStack { Text(listing.productID).foregroundStyle(.secondary).monospaced(); Text(listing.title.isEmpty ? "Untitled listing" : listing.title); Spacer(); Text(listing.status).foregroundStyle(.secondary) }
                            .padding(.vertical, 3)
                        }
                    }
                } else { ProgressView("Reading inventory…") }
            }.padding(32)
        }
    }
}

struct Metric: View {
    let title: String; let value: String; let symbol: String
    var body: some View { GroupBox { HStack { Image(systemName: symbol).foregroundStyle(.orange); VStack(alignment: .leading) { Text(value).font(.title2.weight(.semibold)); Text(title).foregroundStyle(.secondary) }; Spacer() } }.frame(maxWidth: .infinity) }
}

struct InventoryView: View {
    @EnvironmentObject private var store: InventoryStore
    let showArchived: Bool
    @State private var query = ""; @State private var selection: ListingSummary.ID?
    @State private var archiveTarget: ListingSummary?
    @State private var unarchiveTarget: ListingSummary?
    @FocusState private var searchFocused: Bool
    var filtered: [ListingSummary] { store.listings.filter { listing in
        (!showArchived ? !listing.archived : listing.archived) && (query.isEmpty || [listing.title, listing.productID, listing.model].joined(separator: " ").localizedCaseInsensitiveContains(query))
    } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text(showArchived ? "Archive" : "Inventory").font(.largeTitle.weight(.semibold)); Spacer(); if !showArchived { Button("Add product", systemImage: "plus") { store.beginCreate() } } }
            Table(filtered, selection: $selection) {
                TableColumn("Product ID") { Text($0.productID).monospaced() }.width(90)
                TableColumn("Title") { Text($0.title.isEmpty ? "Untitled listing" : $0.title) }.width(min: 220, ideal: 300)
                TableColumn("Model") { Text($0.model) }
                TableColumn("Price") { Text($0.priceText) }.width(80)
                TableColumn("Condition") { Text($0.condition) }.width(110)
                TableColumn("Status") { Text($0.archived ? "Archived" : ($0.active ? "Visible" : "Inactive")).foregroundStyle($0.active ? .green : .secondary) }.width(90)
                TableColumn("Media") { Image(systemName: $0.cover.isEmpty ? "photo.badge.exclamationmark" : "photo") }.width(55)
            }
            .contextMenu(forSelectionType: ListingSummary.ID.self) { ids in
                if let id = ids.first, let listing = store.listings.first(where: { $0.id == id }) {
                    Button("Preview page") { store.preview(id) }
                    Button("Edit") { store.open(id) }
                    if listing.archived {
                        Button("Unarchive listing") { unarchiveTarget = listing }
                    } else {
                        Button(listing.active ? "Hide listing" : "Make listing visible") {
                            Task { await store.setVisibility(id, active: !listing.active) }
                        }
                        Divider()
                        Button("Archive listing", role: .destructive) { archiveTarget = listing }
                    }
                    Divider()
                    Button("Regenerate listing") { Task { await store.publish(id) } }
                }
            } primaryAction: { ids in if let id = ids.first { store.open(id) } }
        }
        .padding(28)
        .searchable(text: $query, prompt: "Search title, ID, or model")
        .focused($searchFocused)
        .onChange(of: selection) { _, newSelection in
            store.selectedListingID = newSelection
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusInventorySearch)) { _ in
            searchFocused = true
        }
        .sheet(item: $archiveTarget) { listing in
            ArchiveListingSheet(listing: listing) { soldDate, salePrice in
                Task { await store.archive(listing.id, soldDate: soldDate, salePrice: salePrice) }
            }
        }
        .alert("Unarchive listing?", isPresented: Binding(get: { unarchiveTarget != nil }, set: { if !$0 { unarchiveTarget = nil } })) {
            Button("Unarchive") {
                if let listing = unarchiveTarget { Task { await store.unarchive(listing.id) } }
                unarchiveTarget = nil
            }
            Button("Cancel", role: .cancel) { unarchiveTarget = nil }
        } message: {
            Text("This returns the listing to Inventory as inactive. It will not become visible until you make it visible.")
        }
    }
}

struct ArchiveListingSheet: View {
    let listing: ListingSummary
    let onArchive: (Date, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var soldDate = Date()
    @State private var salePrice = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Archive \(listing.title.isEmpty ? listing.productID : listing.title)")
                .font(.title2.weight(.semibold))
            Text("Archiving marks this listing as sold and removes it from the active collection.")
                .foregroundStyle(.secondary)
            DatePicker("Sale date", selection: $soldDate, displayedComponents: .date)
            TextField("Sale price (GBP, optional)", text: $salePrice)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Archive", role: .destructive) {
                    onArchive(soldDate, salePrice)
                    dismiss()
                }
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

struct AddProductView: View {
    @EnvironmentObject private var store: InventoryStore
    var body: some View { ContentUnavailableView("Add a product", systemImage: "plus.circle", description: Text("Start a guided inventory record, then add photography and a condition report." )).toolbar { Button("Create product") { store.beginCreate() } } }
}

struct AuditView: View {
    @EnvironmentObject private var store: InventoryStore
    var body: some View { VStack(alignment: .leading, spacing: 16) { HStack { Text("Inventory audit").font(.largeTitle.weight(.semibold)); Button("Run audit") { Task { await store.runAudit() } } }; if let audit = store.audit { if audit.issues.isEmpty { ContentUnavailableView("No issues found", systemImage: "checkmark.seal") } else { List(audit.issues) { issue in Label("\(issue.listing): \(issue.message)", systemImage: issue.severity == "error" ? "xmark.octagon" : "exclamationmark.triangle").foregroundStyle(issue.severity == "error" ? .red : .orange) } } } else { Text("Checks listing JSON, media, generated pages, status consistency, and IDs.").foregroundStyle(.secondary) }; Spacer() }.padding(28) }
}

struct PublishingView: View {
    @EnvironmentObject private var store: InventoryStore
    var body: some View { VStack(alignment: .leading, spacing: 18) { Text("Publishing").font(.largeTitle.weight(.semibold)); Text("Generate every listing page and refresh only the protected inventory regions of the collection and archive pages.").foregroundStyle(.secondary); HStack { Button("Regenerate website", systemImage: "arrow.clockwise") { store.showRegenerateConfirmation = true }.buttonStyle(.borderedProminent); Button("Pull from GitHub Pages", systemImage: "arrow.down.to.line") { Task { await store.pullFromGitHub() } }.disabled(!store.repositoryValid); Button("Push to GitHub Pages", systemImage: "arrow.up.to.line") { store.showPushSheet = true }.disabled(!store.repositoryValid) }; if !store.publishStatus.isEmpty { Text(store.publishStatus).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }; Spacer() }.padding(28) }
}

struct LogsView: View {
    @EnvironmentObject private var store: InventoryStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Activity log").font(.title2.weight(.semibold)); Spacer(); Button("Clear") { store.logEntries.removeAll() }.disabled(store.logEntries.isEmpty) }
            if store.logEntries.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "text.page", description: Text("Publishing activity will appear here."))
            } else {
                ScrollView {
                    Text(store.logEntries.joined(separator: "\n"))
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(24)
    }
}

struct ProgressDetailsView: View { @EnvironmentObject private var store: InventoryStore; @Environment(\.dismiss) private var dismiss; @State private var expanded = false; var body: some View { VStack(alignment: .leading, spacing: 16) { HStack { ProgressView(); Text(store.activity?.title ?? "No current action").font(.title3.weight(.semibold)); Spacer(); Button("Close") { dismiss() } }; DisclosureGroup("More Info", isExpanded: $expanded) { ScrollView { Text(store.activity?.details ?? "The action has completed.").font(.system(.body, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }.frame(minHeight: 180) }; Spacer() }.padding(24).frame(width: 520, height: 320) } }

struct GitPushSheet: View {
    @EnvironmentObject private var store: InventoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var commitMessage = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Push to GitHub Pages").font(.title2.weight(.semibold))
            Text("This will run git add ., create a commit, and push the selected Reboot Archive repository to its configured remote.").foregroundStyle(.secondary)
            TextField("Commit message", text: $commitMessage)
            HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Commit & Push") { Task { await store.pushToGitHub(message: commitMessage); if !store.showingMessage { dismiss() } } }.buttonStyle(.borderedProminent).disabled(commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.pushing) }
        }.padding(24).frame(width: 440)
    }
}

struct ListingPagePreview: View {
    let pageURL: URL
    let repositoryURL: URL
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) { Text("Listing preview").font(.headline); Text(pageURL.deletingLastPathComponent().lastPathComponent).foregroundStyle(.secondary).font(.caption) }
                Spacer()
                Button("Close") { dismiss() }
            }.padding(14)
            Divider()
            ListingWebView(pageURL: pageURL, repositoryURL: repositoryURL)
        }.frame(minWidth: 880, minHeight: 680)
    }
}

struct ListingWebView: NSViewRepresentable {
    let pageURL: URL
    let repositoryURL: URL
    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.loadFileURL(pageURL, allowingReadAccessTo: repositoryURL)
        return view
    }
    func updateNSView(_ webView: WKWebView, context: Context) {
        if webView.url != pageURL { webView.loadFileURL(pageURL, allowingReadAccessTo: repositoryURL) }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: InventoryStore
    @State private var importing = false
    var body: some View { Form { Section("Repository") { Text(store.repository.path).textSelection(.enabled); Button("Choose Reboot Archive folder…") { importing = true }; if store.repositoryValid { Label("Backend ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }; Section("Backups") { Text("A dated inventory backup is created before changes that write records, media, or published pages.").foregroundStyle(.secondary); Button("Show backup locations") { Task { await store.showBackups() } } } }.formStyle(.grouped).navigationTitle("Settings").fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in store.selectRepository(result) } }
}
