import AppKit
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

struct ListingEditor: View {
    @EnvironmentObject private var store: InventoryStore
    @Environment(\.dismiss) private var dismiss
    let listing: [String: Any]?
    @State private var loaded: [String: Any]?
    @State private var title = ""
    @State private var category = "Other"
    @State private var series = "other"
    @State private var model = ""
    @State private var description = ""
    @State private var condition = ""
    @State private var storage = ""
    @State private var ram = ""
    @State private var price = ""
    @State private var ebay = ""
    @State private var cover: URL?
    @State private var photos: [URL] = []
    @State private var report: URL?
    @State private var existingCover: URL?
    @State private var existingPhotos: [URL] = []
    @State private var existingReport: URL?
    @State private var draggedPhoto: URL?
    @State private var quickLookItem: URL?
    @State private var listingPreviewURL: URL?
    @State private var saving = false
    @State private var editorError: String?
    @State private var showArchiveSheet = false
    @State private var showUnarchiveConfirmation = false

    enum PickerKind: String, Identifiable { case cover, photos, report; var id: String { rawValue } }
    var record: [String: Any]? { let source = loaded ?? listing; return (source?["listing"] as? [String: Any]) ?? source }
    var existingID: String? { record?["Product ID"] as? String }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                GroupBox("Identity") {
                    VStack(alignment: .leading, spacing: 10) {
                    TextField("Title", text: $title)
                    Picker("Category", selection: $category) { ForEach(["Desktop", "Portable", "Music", "Accessories", "Other"], id: \.self) { Text($0) } }
                    Picker("Device series", selection: $series) { ForEach(["iPhone", "iPad", "Mac", "iPod", "other"], id: \.self) { Text($0) } }
                    TextField("Model", text: $model)
                    }
                }
                GroupBox("Condition & pricing") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Condition", text: $condition); TextField("Storage", text: $storage); TextField("RAM", text: $ram)
                        TextField("Price (GBP)", text: $price); TextField("eBay link", text: $ebay)
                    }
                }
                GroupBox("Description") { TextEditor(text: $description).frame(minHeight: 130) }
                if let existingID {
                    GroupBox("Listing controls") {
                        HStack {
                            if record?["Archived"] as? Bool == true {
                                Button("Unarchive listing") { showUnarchiveConfirmation = true }
                            } else {
                                let active = record?["Active"] as? Bool ?? false
                                Button(active ? "Hide listing" : "Make listing visible") {
                                    Task { await store.setVisibility(existingID, active: !active) }
                                }
                                Button("Archive listing", role: .destructive) { showArchiveSheet = true }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }
                GroupBox("Media") {
                    MediaRow(title: "Cover photograph") {
                        if let existingCover { mediaTile(existingCover, removable: true) }
                        if let cover { mediaTile(cover, removable: false) }
                        if existingCover == nil && cover == nil { addTile { openPicker(.cover) } }
                    }
                    MediaRow(title: "Additional photographs") {
                        ForEach(Array(existingPhotos.enumerated()), id: \.element) { index, photo in
                            mediaTile(photo, removable: true)
                                .overlay(alignment: .bottomLeading) {
                                    Text("\(index + 1)").font(.caption2.weight(.bold)).padding(4).background(.regularMaterial, in: Capsule()).padding(4)
                                }
                                .onDrag { draggedPhoto = photo; return NSItemProvider(object: photo.lastPathComponent as NSString) }
                                .onDrop(of: [.text], delegate: PhotoDropDelegate(destination: photo, photos: $existingPhotos, draggedPhoto: $draggedPhoto, onReorder: persistPhotoOrder))
                        }
                        ForEach(photos, id: \.self) { mediaTile($0, removable: false) }
                        addTile { openPicker(.photos) }
                    }
                    MediaRow(title: "Condition report") {
                        if let existingReport { mediaTile(existingReport, removable: true) }
                        if let report { mediaTile(report, removable: false) }
                        if existingReport == nil && report == nil { addTile { openPicker(.report) } }
                    }
                }
                }
                .padding(20)
            }
            .navigationTitle(existingID ?? "New product")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if let existingID {
                    ToolbarItem { Button("Preview") { previewListing(existingID) } }
                }
                ToolbarItem(placement: .confirmationAction) { Button(existingID == nil ? "Create" : "Done") { Task { await save() } }.disabled(saving || title.isEmpty || model.isEmpty) }
            }
            .onAppear { if let listing { loaded = listing; populate(listing) } }
            .sheet(isPresented: Binding(get: { quickLookItem != nil }, set: { if !$0 { quickLookItem = nil } })) { if let item = quickLookItem { QuickLookSheet(item: item) } }
            .sheet(isPresented: Binding(get: { listingPreviewURL != nil }, set: { if !$0 { listingPreviewURL = nil } })) { if let url = listingPreviewURL { ListingPagePreview(pageURL: url, repositoryURL: store.repository) } }
            .alert("Media could not be added", isPresented: Binding(get: { editorError != nil }, set: { if !$0 { editorError = nil } })) { Button("OK", role: .cancel) {} } message: { Text(editorError ?? "") }
            .sheet(isPresented: $showArchiveSheet) {
                if let id = existingID {
                    ArchiveListingSheet(listing: ListingSummary(["Product ID": id, "Title": title])) { soldDate, salePrice in
                        Task { await store.archive(id, soldDate: soldDate, salePrice: salePrice); dismiss() }
                    }
                }
            }
            .alert("Unarchive listing?", isPresented: $showUnarchiveConfirmation) {
                Button("Unarchive") {
                    if let id = existingID { Task { await store.unarchive(id); dismiss() } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This returns the listing to Inventory as inactive. It will not become visible until you make it visible.")
            }
        }.frame(minWidth: 680, minHeight: 700)
    }

    @ViewBuilder private func mediaTile(_ url: URL, removable: Bool) -> some View { MediaTile(url: url, removable: removable, onRemove: { remove(url) }, onQuickLook: { quickLookItem = url }) }
    private func addTile(action: @escaping () -> Void) -> some View { Button(action: action) { Image(systemName: "plus.square.dashed").font(.system(size: 34)).frame(width: 82, height: 82) }.buttonStyle(.plain).accessibilityLabel("Add media") }

    private func populate(_ response: [String: Any]) {
        guard let item = response["listing"] as? [String: Any] else { return }
        title = item["Title"] as? String ?? ""; category = item["Category"] as? String ?? "Other"; series = item["Device Series"] as? String ?? "other"; model = item["Device Model"] as? String ?? ""; description = item["Description"] as? String ?? ""; condition = item["Condition"] as? String ?? ""; storage = item["Storage (optional value)"] as? String ?? ""; ram = item["RAM (optional value)"] as? String ?? ""; if let number = item["Price (in GBP)"] as? Double { price = String(number) }; ebay = item["eBay link"] as? String ?? ""
        existingCover = (response["coverPath"] as? String).map(URL.init(fileURLWithPath:))
        existingPhotos = (response["imagePaths"] as? [String] ?? []).map(URL.init(fileURLWithPath:))
        existingReport = (response["reportPath"] as? String).map(URL.init(fileURLWithPath:))
    }
    private func openPicker(_ kind: PickerKind) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = kind == .photos
        panel.allowedContentTypes = kind == .report ? [.pdf] : [.image]
        panel.prompt = kind == .photos ? "Add photographs" : "Choose file"
        panel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in importFiles(panel.urls, kind: kind) }
        }
    }
    private func previewListing(_ productID: String) {
        let page = store.repository.appendingPathComponent("inventory/\(productID)/listing.html")
        guard FileManager.default.fileExists(atPath: page.path) else {
            editorError = "The generated listing page does not exist yet. Save or regenerate the listing first."
            return
        }
        listingPreviewURL = page
    }
    private func importFiles(_ urls: [URL], kind: PickerKind) {
        do {
            let staged = try stageImportedFiles(urls)
            switch kind { case .cover: cover = staged.first; case .photos: photos += staged; case .report: report = staged.first }
            if existingID != nil { Task { await saveSelectedMedia() } }
        } catch { editorError = error.localizedDescription }
    }
    private func stageImportedFiles(_ urls: [URL]) throws -> [URL] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RebootArchiveImportedMedia", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try urls.map { source in
            let accessedSecurityScope = source.startAccessingSecurityScopedResource()
            defer { if accessedSecurityScope { source.stopAccessingSecurityScopedResource() } }
            let destination = directory.appendingPathComponent("\(UUID().uuidString)-\(source.lastPathComponent)")
            try FileManager.default.copyItem(at: source, to: destination)
            return destination
        }
    }
    private func remove(_ url: URL) {
        if cover == url { cover = nil; return }; if let index = photos.firstIndex(of: url) { photos.remove(at: index); return }; if report == url { report = nil; return }; guard let id = existingID else { return }
        Task { do { let result = try await Backend.shared.call(repository: store.repository, operation: "removeMedia", payload: ["productId": id, "filename": url.lastPathComponent]); loaded = result; populate(result) } catch { editorError = error.localizedDescription } }
    }
    private func saveSelectedMedia() async {
        guard let id = existingID, cover != nil || !photos.isEmpty || report != nil else { return }
        do {
            var media: [String: Any] = ["productId": id, "images": photos.map(\.path)]
            if let cover { media["cover"] = cover.path }
            if let report { media["report"] = report.path }
            let result = try await Backend.shared.call(
                repository: store.repository, operation: "addMedia", payload: media
            )
            cover = nil
            photos = []
            report = nil
            loaded = result
            populate(result)
            await store.reload()
        } catch { editorError = error.localizedDescription }
    }
    private func persistPhotoOrder() {
        guard let id = existingID else { return }
        Task {
            do {
                let result = try await Backend.shared.call(repository: store.repository, operation: "reorderMedia", payload: ["productId": id, "images": existingPhotos.map(\.lastPathComponent)])
                loaded = result
                populate(result)
            } catch { store.present(error) }
        }
    }
    private func save() async {
        saving = true; defer { saving = false }
        let changes: [String: Any] = ["Title": title, "Category": category, "Device Series": series, "Device Model": model, "Description": description, "Condition": condition, "Storage (optional value)": storage.isEmpty ? NSNull() : storage, "RAM (optional value)": ram.isEmpty ? NSNull() : ram, "Price (in GBP)": price, "eBay link": ebay]
        do {
            let id: String
            if let existingID { _ = try await Backend.shared.call(repository: store.repository, operation: "updateListing", payload: ["productId": existingID, "changes": changes]); id = existingID } else { let created = try await Backend.shared.call(repository: store.repository, operation: "createListing", payload: ["listing": changes]); id = ((created["listing"] as? [String: Any])?["Product ID"] as? String) ?? "" }
            if cover != nil || !photos.isEmpty || report != nil { var media: [String: Any] = ["productId": id, "images": photos.map(\.path)]; if let cover { media["cover"] = cover.path }; if let report { media["report"] = report.path }; _ = try await Backend.shared.call(repository: store.repository, operation: "addMedia", payload: media) }
            await store.reload(); dismiss()
        } catch { editorError = error.localizedDescription }
    }
}

private struct MediaRow<Content: View>: View { let title: String; @ViewBuilder let content: Content; var body: some View { VStack(alignment: .leading, spacing: 8) { Text(title).foregroundStyle(.secondary); ScrollView(.horizontal) { HStack(spacing: 10) { content } } }.padding(.vertical, 12) } }
private struct MediaTile: View {
    let url: URL; let removable: Bool; let onRemove: () -> Void; let onQuickLook: () -> Void; @State private var hovering = false
    var body: some View { ZStack(alignment: .topTrailing) { Group { if let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().scaledToFill() } else { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().padding(14) } }.frame(width: 82, height: 82).background(.quaternary, in: RoundedRectangle(cornerRadius: 8)).clipShape(RoundedRectangle(cornerRadius: 8)).padding(.top, 8).padding(.trailing, 8).onTapGesture(count: 2, perform: onQuickLook); if removable && hovering { Button(action: onRemove) { Image(systemName: "minus.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .red) }.buttonStyle(.plain).padding(2).accessibilityLabel("Remove \(url.lastPathComponent)") } }.frame(width: 96, height: 96).onHover { hovering = $0 }.help("Double-click to preview") }
}
private struct PhotoDropDelegate: DropDelegate {
    let destination: URL
    @Binding var photos: [URL]
    @Binding var draggedPhoto: URL?
    let onReorder: () -> Void
    func dropEntered(info: DropInfo) {
        guard let draggedPhoto, draggedPhoto != destination,
              let from = photos.firstIndex(of: draggedPhoto), let to = photos.firstIndex(of: destination) else { return }
        withAnimation { photos.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
    }
    func performDrop(info: DropInfo) -> Bool { onReorder(); draggedPhoto = nil; return true }
}
private struct QuickLookSheet: View { let item: URL; @Environment(\.dismiss) private var dismiss; var body: some View { VStack(spacing: 0) { HStack { Text(item.lastPathComponent).font(.headline); Spacer(); Button("Close") { dismiss() } }.padding(12); Divider(); QuickLookPreview(item: item) }.frame(minWidth: 680, minHeight: 560) } }
private struct QuickLookPreview: NSViewRepresentable { let item: URL; func makeNSView(context: Context) -> QLPreviewView { let preview = QLPreviewView(frame: .zero, style: .normal)!; preview.previewItem = item as NSURL; return preview }; func updateNSView(_ view: QLPreviewView, context: Context) { view.previewItem = item as NSURL } }
