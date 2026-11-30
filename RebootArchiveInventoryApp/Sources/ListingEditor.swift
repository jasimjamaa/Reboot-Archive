import SwiftUI
import UniformTypeIdentifiers

struct ListingEditor: View {
    @EnvironmentObject private var store: InventoryStore; @Environment(\.dismiss) private var dismiss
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
    @State private var cover: URL?; @State private var photos: [URL] = []; @State private var report: URL?; @State private var picker: PickerKind?; @State private var saving = false
    enum PickerKind: String, Identifiable { case cover, photos, report; var id: String { rawValue } }
    var record: [String: Any]? { let source = loaded ?? listing; return (source?["listing"] as? [String: Any]) ?? source }
    var existingID: String? { record?["Product ID"] as? String }
    var body: some View { NavigationStack { Form { Section("Identity") { TextField("Title", text: $title); Picker("Category", selection: $category) { ForEach(["Desktop", "Portable", "Music", "Accessories", "Other"], id: \.self) { Text($0) } }; Picker("Device series", selection: $series) { ForEach(["iPhone", "iPad", "Mac", "iPod", "other"], id: \.self) { Text($0) } }; TextField("Model", text: $model) }; Section("Condition & pricing") { TextField("Condition", text: $condition); TextField("Storage", text: $storage); TextField("RAM", text: $ram); TextField("Price (GBP)", text: $price); TextField("eBay link", text: $ebay) }; Section("Description") { TextEditor(text: $description).frame(minHeight: 130) }; Section("Media") { Button(cover == nil ? "Choose cover photograph…" : "Replace cover photograph…") { picker = .cover }; Button("Add additional photographs…") { picker = .photos }; if !photos.isEmpty { Text("\(photos.count) photograph(s) ready to add").foregroundStyle(.secondary) }; Button(report == nil ? "Choose condition report PDF…" : "Replace condition report PDF…") { picker = .report } } }.navigationTitle(existingID ?? "New product").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; if let existingID { ToolbarItem { Button("Preview") { store.preview(existingID) } } }; ToolbarItem(placement: .confirmationAction) { Button(existingID == nil ? "Create" : "Save") { Task { await save() } }.disabled(saving || title.isEmpty || model.isEmpty) } }.fileImporter(isPresented: Binding(get: { picker != nil }, set: { if !$0 { picker = nil } }), allowedContentTypes: picker == .report ? [.pdf] : [.image], allowsMultipleSelection: picker == .photos) { result in chooseFiles(result) }.onAppear { if let listing { loaded = listing; populate(listing) } }.onReceive(NotificationCenter.default.publisher(for: .openListing)) { note in if let data = note.object as? [String: Any] { populate(data); loaded = data } } }.frame(minWidth: 620, minHeight: 650) }
    func populate(_ response: [String: Any]) { guard let item = response["listing"] as? [String: Any] else { return }; title = item["Title"] as? String ?? ""; category = item["Category"] as? String ?? "Other"; series = item["Device Series"] as? String ?? "other"; model = item["Device Model"] as? String ?? ""; description = item["Description"] as? String ?? ""; condition = item["Condition"] as? String ?? ""; storage = item["Storage (optional value)"] as? String ?? ""; ram = item["RAM (optional value)"] as? String ?? ""; if let number = item["Price (in GBP)"] as? Double { price = String(number) }; ebay = item["eBay link"] as? String ?? "" }
    func chooseFiles(_ result: Result<[URL], Error>) { guard case .success(let urls) = result, let kind = picker else { return }; switch kind { case .cover: cover = urls.first; case .photos: photos += urls; case .report: report = urls.first }; picker = nil }
    func save() async { saving = true; defer { saving = false }; let record: [String: Any] = ["Title": title, "Category": category, "Device Series": series, "Device Model": model, "Description": description, "Condition": condition, "Storage (optional value)": storage.isEmpty ? NSNull() : storage, "RAM (optional value)": ram.isEmpty ? NSNull() : ram, "Price (in GBP)": price, "eBay link": ebay]
        do { let id: String; if let existingID { _ = try await Backend.shared.call(repository: store.repository, operation: "updateListing", payload: ["productId": existingID, "changes": record]); id = existingID } else { let created = try await Backend.shared.call(repository: store.repository, operation: "createListing", payload: ["listing": record]); id = ((created["listing"] as? [String: Any])?["Product ID"] as? String) ?? "" }; if cover != nil || !photos.isEmpty || report != nil { var media: [String: Any] = ["productId": id, "images": photos.map(\.path)]; if let cover { media["cover"] = cover.path }; if let report { media["report"] = report.path }; _ = try await Backend.shared.call(repository: store.repository, operation: "addMedia", payload: media) }; await store.reload(); dismiss() } catch { store.present(error) } }
}
