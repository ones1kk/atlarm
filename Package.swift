// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Atlarm",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Atlarm", targets: ["Atlarm"]),
    ],
    targets: [
        // Network and DTOs. Depends on Foundation only.
        .target(name: "AtlassianAPI"),
        // Domain, state and policies. Must not import AppKit or SwiftUI.
        .target(name: "NotifierCore", dependencies: ["AtlassianAPI"]),
        // macOS integrations (Keychain, UserNotifications, status item, ...).
        .target(name: "NotifierPlatform", dependencies: ["NotifierCore"]),
        // SwiftUI screens.
        .target(name: "NotifierUI", dependencies: ["NotifierCore"]),
        // Executable. Only wires the modules above together.
        .executableTarget(name: "Atlarm", dependencies: ["NotifierCore", "NotifierPlatform", "NotifierUI"]),
        .testTarget(
            name: "AtlassianAPITests",
            dependencies: ["AtlassianAPI"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "NotifierCoreTests", dependencies: ["NotifierCore"]),
    ]
)
