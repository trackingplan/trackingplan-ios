// swift-tools-version:5.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Trackingplan",
    platforms: [
        .iOS(.v14)
    ],
    products: [
        // Products define the executables and libraries a package produces, and make them visible to other packages.
        .library(
            name: "Trackingplan",
            targets: ["Trackingplan"])

    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.31.0"),
    ],
    targets: [
        // Targets are the basic building blocks of a package. A target can define a module or a test suite.
        // Targets can depend on other targets in this package, and on products in packages this package depends on.
        .target(
            name: "Trackingplan",
            dependencies: [
                "TrackingplanShared",
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            exclude: ["External/cURL/LICENSE", "External/NetworkInterceptor/LICENSE"],
            resources: [.copy("PrivacyInfo.xcprivacy")]),
        .binaryTarget(
            name: "TrackingplanShared",
            path: "./Frameworks/TrackingplanShared.xcframework"),
        .testTarget(
            name: "TrackingplanTests",
            dependencies: ["Trackingplan"]),
    ],
    swiftLanguageVersions: [.v5]
)
