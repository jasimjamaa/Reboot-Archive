import Foundation
import SwiftUI

struct ListingSummary: Identifiable, Hashable {
    let productID, title, model, condition, cover, status: String
    let price: Double?; let active, archived: Bool
    var id: String { productID }
    var priceText: String { price.map { $0.formatted(.currency(code: "GBP")) } ?? "—" }
    init(_ data: [String: Any]) { productID = data["Product ID"] as? String ?? ""; title = data["Title"] as? String ?? ""; model = data["Device Model"] as? String ?? ""; condition = data["Condition"] as? String ?? ""; cover = data["Cover image"] as? String ?? ""; status = data["Status"] as? String ?? "available"; price = data["Price (in GBP)"] as? Double; active = data["Active"] as? Bool ?? false; archived = data["Archived"] as? Bool ?? false }
}

struct Dashboard { let active, inactive, archived, withoutPhotos, incomplete: Int; let activeStockValue: String; let recent: [ListingSummary]
    init(_ data: [String: Any]) { active = data["active"] as? Int ?? 0; inactive = data["inactive"] as? Int ?? 0; archived = data["archived"] as? Int ?? 0; withoutPhotos = data["withoutPhotos"] as? Int ?? 0; incomplete = data["incomplete"] as? Int ?? 0; let amount = data["activeStockValue"] as? Double ?? 0; activeStockValue = amount.formatted(.currency(code: "GBP")); recent = (data["recent"] as? [[String: Any]] ?? []).map(ListingSummary.init) }
}
struct AuditIssue: Identifiable { let id = UUID(); let severity, listing, message: String }
struct Audit { let issues: [AuditIssue]; init(_ data: [String: Any]) { issues = (data["issues"] as? [[String: String]] ?? []).map { AuditIssue(severity: $0["severity"] ?? "warning", listing: $0["listing"] ?? "—", message: $0["message"] ?? "Unknown issue") } } }
struct ActivityState { let title: String; var details: String }

@MainActor final class InventoryStore: ObservableObject {
    @AppStorage("repositoryBookmark") private var repositoryBookmark = Data()
    @Published var repository = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    @Published var repositoryValid = false; @Published var listings: [ListingSummary] = []; @Published var dashboard: Dashboard?; @Published var audit: Audit?
    @Published var showEditor = false; @Published var editorListing: [String: Any]?; @Published var showPushSheet = false; @Published var previewURL: URL?; @Published var showingProgress = false; @Published var activity: ActivityState?; @Published var showingMessage = false; @Published var message = ""; @Published var publishStatus = ""; @Published var pushing = false; @Published var selectedListingID: String?; @Published var showRegenerateConfirmation = false; @Published var logEntries: [String] = []; @Published var selectedSection: AppSection? = .overview
    init() { var stale = false; if !repositoryBookmark.isEmpty, let resolved = try? URL(resolvingBookmarkData: repositoryBookmark, bookmarkDataIsStale: &stale) { repository = resolved } }
    func selectRepository(_ result: Result<URL, Error>) { guard case .success(let url) = result else { return }; guard url.startAccessingSecurityScopedResource() else { return }; defer { url.stopAccessingSecurityScopedResource() }; repository = url; repositoryBookmark = (try? url.bookmarkData()) ?? Data(); Task { await reload() } }
    func reload() async { do { repositoryValid = true; let inventory = try await Backend.shared.call(repository: repository, operation: "listInventory"); listings = (inventory["listings"] as? [[String: Any]] ?? []).map(ListingSummary.init); dashboard = Dashboard(try await Backend.shared.call(repository: repository, operation: "dashboard")) } catch { repositoryValid = false; present(error) } }
    func beginCreate() { editorListing = nil; showEditor = true }
    func open(_ id: String) { Task { do { editorListing = try await Backend.shared.call(repository: repository, operation: "getListing", payload: ["productId": id]); showEditor = true } catch { present(error) } } }
    func preview(_ id: String) {
        let page = repository.appendingPathComponent("inventory/\(id)/listing.html")
        guard FileManager.default.fileExists(atPath: page.path) else {
            present(BackendError.response("The generated listing page for \(id) does not exist. Regenerate it before previewing."))
            return
        }
        previewURL = page
    }
    func setVisibility(_ id: String, active: Bool) async {
        await updateListingState(operation: "setVisibility", payload: ["productId": id, "active": active])
    }
    func toggleSelectedListingVisibility() {
        guard let id = selectedListingID, let listing = listings.first(where: { $0.id == id }) else { return }
        guard !listing.archived else {
            present(BackendError.response("Archived listings cannot be made visible. Unarchive the listing first."))
            return
        }
        Task { await setVisibility(id, active: !listing.active) }
    }
    func archive(_ id: String, soldDate: Date, salePrice: String) async {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        await updateListingState(
            operation: "archiveListing",
            payload: ["productId": id, "soldDate": formatter.string(from: soldDate), "salePrice": salePrice]
        )
    }
    func unarchive(_ id: String) async {
        await updateListingState(operation: "unarchiveListing", payload: ["productId": id])
    }
    private func updateListingState(operation: String, payload: [String: Any]) async {
        do {
            _ = try await Backend.shared.call(repository: repository, operation: operation, payload: payload)
            log("Completed \(operation) for \(payload["productId"] as? String ?? "listing").")
            await reload()
        } catch {
            log("\(operation) failed: \(error.localizedDescription)")
            present(error)
        }
    }
    func publish(_ id: String? = nil) async { let target = id.map { "listing \($0)" } ?? "entire website"; log("Regenerating \(target)."); startActivity("Regenerating website", "Starting Python publishing backend…"); await Task.yield(); do { var payload: [String: Any] = [:]; if let id { payload["productId"] = id }; let output = try await Backend.shared.call(repository: repository, operation: "regenerate", payload: payload); publishStatus = "Published \(output["count"] ?? 0) listing(s)."; log(publishStatus); finishActivity("Published \(output["count"] ?? 0) listing(s)."); await reload() } catch { log("Publishing failed: \(error.localizedDescription)"); failActivity(error) } }
    func runAudit() async { log("Starting inventory audit."); startActivity("Auditing inventory", "Checking listing JSON, media, and generated pages…"); await Task.yield(); do { audit = Audit(try await Backend.shared.call(repository: repository, operation: "audit")); log("Inventory audit completed."); finishActivity("Audit completed.") } catch { log("Inventory audit failed: \(error.localizedDescription)"); failActivity(error) } }
    func showBackups() async { do { let data = try await Backend.shared.call(repository: repository, operation: "backups"); message = "Backups:\n" + ((data["backups"] as? [String]) ?? []).joined(separator: "\n"); showingMessage = true } catch { present(error) } }
    func pushToGitHub(message commitMessage: String) async {
        guard !commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            present(BackendError.response("Enter a commit message before pushing."))
            return
        }
        pushing = true; startActivity("Pushing to GitHub Pages", "git add ."); await Task.yield()
        defer { pushing = false }
        do {
            let output = try Backend.shared.gitPush(repository: repository, commitMessage: commitMessage)
            publishStatus = "Pushed to GitHub Pages.\n\(output)"
            log("Pushed to GitHub Pages.")
            finishActivity(output)
            await reload()
        } catch { log("GitHub Pages push failed: \(error.localizedDescription)"); failActivity(error) }
    }
    func pullFromGitHub() async { log("Pulling from GitHub Pages."); startActivity("Pulling from GitHub Pages", "git pull"); await Task.yield(); do { let output = try Backend.shared.gitPull(repository: repository); publishStatus = "Pulled from GitHub Pages.\n\(output)"; log("Pulled from GitHub Pages."); finishActivity(output); await reload() } catch { log("GitHub Pages pull failed: \(error.localizedDescription)"); failActivity(error) } }
    func startActivity(_ title: String, _ details: String) { activity = ActivityState(title: title, details: details) }
    func finishActivity(_ details: String) { activity = nil; publishStatus = publishStatus.isEmpty ? details : publishStatus }
    func failActivity(_ error: Error) { activity = nil; present(error) }
    func present(_ error: Error) { message = error.localizedDescription; showingMessage = true }
    func log(_ entry: String) {
        let timestamp = Date.now.formatted(date: .omitted, time: .standard)
        logEntries.append("[\(timestamp)] \(entry)")
    }
}
extension Notification.Name {
    static let openListing = Notification.Name("openListing")
    static let focusInventorySearch = Notification.Name("focusInventorySearch")
}

enum BackendError: LocalizedError { case response(String), timeout; var errorDescription: String? { switch self { case .response(let message): message; case .timeout: "The Python backend did not finish within 30 seconds." } } }
@MainActor final class Backend {
    static let shared = Backend()
    func call(repository: URL, operation: String, payload: [String: Any] = [:]) async throws -> [String: Any] {
        let script = repository.appendingPathComponent("inventory_api.py")
        guard FileManager.default.fileExists(atPath: script.path) else { throw BackendError.response("inventory_api.py is missing from the selected repository.") }
        let request: [String: Any] = ["requestId": UUID().uuidString, "operation": operation, "repository": repository.path, "payload": payload]
        let requestData = try JSONSerialization.data(withJSONObject: request)
        guard let input = String(data: requestData, encoding: .utf8) else {
            throw BackendError.response("Could not encode the backend request as UTF-8 JSON.")
        }
        return try run(script: script, input: input + "\n")
    }
    private func run(script: URL, input: String) throws -> [String: Any] {
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/env"); process.arguments = ["python3", script.path]
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe(); process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
        let completed = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in completed.signal() }
        try process.run(); stdin.fileHandleForWriting.write(Data(input.utf8)); stdin.fileHandleForWriting.closeFile()
        if completed.wait(timeout: .now() + 30) == .timedOut { process.terminate(); throw BackendError.timeout }
        let output = stdout.fileHandleForReading.readDataToEndOfFile(); let error = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard process.terminationStatus == 0 else { throw BackendError.response(error.isEmpty ? "Python backend failed." : error) }
        guard let object = try JSONSerialization.jsonObject(with: output) as? [String: Any] else { throw BackendError.response("Backend returned invalid JSON.") }
        guard object["ok"] as? Bool == true else { throw BackendError.response(((object["error"] as? [String: Any])?["message"] as? String) ?? "Backend request failed.") }
        return object["data"] as? [String: Any] ?? [:]
    }
    func gitPush(repository: URL, commitMessage: String) throws -> String {
        guard FileManager.default.fileExists(atPath: repository.appendingPathComponent(".git").path) else {
            throw BackendError.response("The selected folder is not a Git repository.")
        }
        guard let authorName = gitConfiguration("user.name", repository: repository),
              let authorEmail = gitConfiguration("user.email", repository: repository),
              !authorName.isEmpty,
              !authorEmail.isEmpty else {
            throw BackendError.response(
                "Git author details are not configured. In Terminal, run: git config --global user.name \"Your Name\" and git config --global user.email \"you@example.com\"."
            )
        }
        var output: [String] = []
        for arguments in [["add", "."], ["commit", "-m", commitMessage], ["push"]] {
            output.append(try runGit(arguments: arguments, repository: repository))
        }
        return output.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    func gitPull(repository: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: repository.appendingPathComponent(".git").path) else { throw BackendError.response("The selected folder is not a Git repository.") }
        return try runGit(arguments: ["pull"], repository: repository)
    }
    private func gitConfiguration(_ key: String, repository: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["config", "--get", key]
        process.currentDirectoryURL = repository
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func runGit(arguments: [String], repository: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = repository
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let completed = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in completed.signal() }
        try process.run()
        if completed.wait(timeout: .now() + 60) == .timedOut {
            process.terminate()
            throw BackendError.timeout
        }
        let standardOutput = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let standardError = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw BackendError.response(standardError.isEmpty ? "git \(arguments[0]) failed." : standardError)
        }
        return [standardOutput, standardError].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
