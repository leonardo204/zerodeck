// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZeroDeckKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ZeroDeckKit", targets: ["ZeroDeckKit"])
    ],
    targets: [
        .target(name: "ZeroDeckKit"),
        .testTarget(name: "ZeroDeckKitTests", dependencies: ["ZeroDeckKit"])
    ]
)
