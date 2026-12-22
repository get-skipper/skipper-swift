// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "skipper-swift",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15)],
    products: [
        .library(name: "SkipperCore", targets: ["SkipperCore"]),
        .library(name: "SkipperXCTest", targets: ["SkipperXCTest"]),
        .library(name: "SkipperTesting", targets: ["SkipperTesting"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"6.0.0")
    ],
    targets: [
        .target(name: "SkipperCore", dependencies: [
            .product(name: "Crypto", package: "swift-crypto"),
            .product(name: "_CryptoExtras", package: "swift-crypto"),
        ]),
        .target(name: "SkipperXCTest", dependencies: ["SkipperCore"]),
        .target(name: "SkipperTesting", dependencies: ["SkipperCore"]),
        .testTarget(name: "SkipperCoreTests", dependencies: ["SkipperCore", "SkipperXCTest"]),
        .testTarget(name: "SkipperXCTestTests", dependencies: ["SkipperXCTest"]),
        .testTarget(name: "SkipperTestingTests", dependencies: ["SkipperTesting"]),
    ]
)
