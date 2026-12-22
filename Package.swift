// swift-tools-version: 5.9
import PackageDescription

// The Xcode target includes these same sources. No iOS SDK is needed for the plan tests.
let package = Package(
    name: "TeshamCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    targets: [
        .target(name: "TeshamCore", path: "App/Core"),
        .testTarget(name: "TeshamCoreTests", dependencies: ["TeshamCore"], path: "Tests/Core")
    ]
)
