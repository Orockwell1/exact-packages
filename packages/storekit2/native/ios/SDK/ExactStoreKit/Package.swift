// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExactStoreKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ExactStoreKit", targets: ["ExactStoreKit"])],
    targets: [
        .target(name: "ExactStoreKit"),
        .testTarget(name: "ExactStoreKitTests", dependencies: ["ExactStoreKit"]),
    ]
)
