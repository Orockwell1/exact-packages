// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StoreKit2Provider",
    platforms: [.iOS(.v17)],
    products: [.library(name: "StoreKit2Provider", targets: ["StoreKit2Provider"])],
    dependencies: [
        .package(path: "../../ios/SDK/ExactStoreKit"),
    ],
    targets: [
        .target(name: "ExactModules"),
        .target(name: "ExactAppModules"),
        .target(
            name: "StoreKit2Provider",
            dependencies: ["ExactStoreKit", "ExactModules", "ExactAppModules"]
        ),
    ]
)
