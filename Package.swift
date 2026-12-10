// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "AEOT",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AEOT", targets: ["AEOT"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.20.0"),
    ],
    targets: [
        .target(
            name: "AEOTCore",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "AEOT",
            dependencies: ["AEOTCore", .product(name: "SwiftTerm", package: "SwiftTerm")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AEOTCoreTests",
            dependencies: ["AEOTCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
