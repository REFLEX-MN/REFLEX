// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "REFLEXCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "REFLEXCore",
            targets: ["REFLEXCore"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", from: "12.7.0"),
        .package(url: "https://github.com/onevcat/Kingfisher", from: "8.0.0"),
    ],
    targets: [
        .target(
            name: "REFLEXCore",
            dependencies: [
                .product(name: "FirebaseAnalytics", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAuth", package: "firebase-ios-sdk"),
                .product(name: "FirebaseFirestore", package: "firebase-ios-sdk"),
                .product(name: "FirebaseMessaging", package: "firebase-ios-sdk"),
                .product(name: "FirebaseRemoteConfig", package: "firebase-ios-sdk"),
                .product(name: "Kingfisher", package: "Kingfisher"),
            ],
            path: "Sources/REFLEXCore"
        ),
        .testTarget(
            name: "REFLEXCoreTests",
            dependencies: ["REFLEXCore"],
            path: "Tests/REFLEXCoreTests"
        ),
    ]
)
