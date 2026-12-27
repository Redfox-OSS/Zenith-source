// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "QuickShareCore", platforms: [.macOS(.v14)],
    products: [.library(name: "QuickShareCore", targets: ["QuickShareCore"])],
    dependencies: [.package(url: "https://github.com/apple/swift-protobuf.git", exact: "1.28.2")],
    targets: [
        .target(name: "QuickShareCore", dependencies: [.product(name: "SwiftProtobuf", package: "swift-protobuf")],
                exclude: ["Proto/UNLICENSE-NearDrop"]),
        .executableTarget(name: "fakephone", dependencies: ["QuickShareCore"]), // stands in for a phone when testing the app
        .testTarget(name: "QuickShareCoreTests", dependencies: ["QuickShareCore"]),
    ])
