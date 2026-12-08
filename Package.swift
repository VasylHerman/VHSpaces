// swift-tools-version: 6.2
import PackageDescription

/// Settings shared by every target: Swift 6 language mode, warnings are errors.
let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "VHSpaces",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "VHSpacesApp", targets: ["VHSpacesApp"]),
        .executable(name: "vhspaces", targets: ["vhspaces"]),
    ],
    targets: [
        // Pure logic: tree, layout, commands, config, reconcile. Foundation only.
        .target(
            name: "VHSpacesCore",
            swiftSettings: strictSettings
        ),
        // The menu bar app: AppKit, Accessibility, Carbon hotkeys, IPC server.
        // Named VHSpacesApp (not VHSpaces) so its binary does not collide with the
        // `vhspaces` CLI on case-insensitive file systems.
        .executableTarget(
            name: "VHSpacesApp",
            dependencies: ["VHSpacesCore"],
            swiftSettings: strictSettings
        ),
        // Command line client.
        .executableTarget(
            name: "vhspaces",
            dependencies: ["VHSpacesCore"],
            swiftSettings: strictSettings
        ),
        // Development tool: the smoke check `mise run remote:check` runs on the test Mac.
        // Not a product: never bundled with the app.
        .executableTarget(
            name: "vhspaces-check",
            dependencies: ["VHSpacesCore"],
            swiftSettings: strictSettings
        ),
        // Test doubles shared by test targets: FakeWindowSystem. Foundation only, like Core.
        .target(
            name: "VHSpacesTestSupport",
            dependencies: ["VHSpacesCore"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "VHSpacesCoreTests",
            dependencies: ["VHSpacesCore", "VHSpacesTestSupport"],
            swiftSettings: strictSettings
        ),
    ]
)
