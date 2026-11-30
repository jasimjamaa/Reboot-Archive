// swift-tools-version: 6.0
import PackageDescription

// Development target. In Xcode, open this package and choose the macOS run
// destination. The source is SwiftUI-only, so it can also be placed in a Mac
// Catalyst target without changing the backend boundary.
let package = Package(
    name: "RebootArchiveInventory",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "RebootArchiveInventory", targets: ["RebootArchiveInventory"])],
    targets: [.executableTarget(name: "RebootArchiveInventory", path: "Sources")]
)
