// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Sentinel",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Sentinel", targets: ["Sentinel"]),
               .executable(name: "SentinelChecks", targets: ["SentinelChecks"])],
    dependencies: [
        .package(path: ".runtime/LiteRTLM")
    ],
    targets: [
        .target(name: "SentinelCore"),
        .executableTarget(name: "Sentinel", dependencies: [
            "SentinelCore", .product(name: "LiteRTLM", package: "LiteRTLM")
        ], linkerSettings: [
            .linkedFramework("AppKit"), .linkedFramework("ApplicationServices"),
            .linkedFramework("ScreenCaptureKit"), .linkedFramework("Vision"),
            .linkedFramework("Security"), .linkedFramework("ServiceManagement")
        ]),
        .executableTarget(name: "SentinelChecks", dependencies: ["SentinelCore"], path: "Tests/SentinelCoreTests")
    ]
)