// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DynamicIsland",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DynamicIsland", targets: ["DynamicIsland"])],
    targets: [
        .target(name: "IslandCore"),
        .executableTarget(
            name: "DynamicIsland",
            dependencies: ["IslandCore"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances")
            ]
        ),
        .testTarget(name: "IslandCoreTests", dependencies: ["IslandCore"]),
        .testTarget(
            name: "DynamicIslandTests",
            dependencies: ["DynamicIsland"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        )
    ]
)
