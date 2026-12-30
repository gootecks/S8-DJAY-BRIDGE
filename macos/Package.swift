// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "S4Bridge",
    platforms: [.macOS(.v12)],
    products: [.executable(name: "S4Bridge", targets: ["S4Bridge"])],
    targets: [
        .executableTarget(
            name: "S4Bridge",
            path: ".",
            exclude: [
                "build-app.sh", "Info.plist", "README.md", "DESIGN.md", "Tests", "S8Views", "S8Preview",
                "S8ViewsTests", "DjaySidebar", "DjaySidebarTests", "S8Control", "S8ControlTests", "S8Host",
                "DjayDecks", "DjayDecksTests", "S8Session", "S8SessionTests", "S8App", "S8AppTests",
                "DJRig", "DJRigTests", "RigAudioRelay", "RelayTests", "Vendor"
            ],
            sources: [
                "S4BridgeApp.swift", "ScreenPreferences.swift", "ScreenSupport.swift",
                "ScreenSupport+Control.swift", "ScreenSettingsView.swift",
                "BridgeController+Screens.swift", "ScreenPrompts.swift", "NIHardwareAgent.swift",
                "NIHardwareAgentNative.swift", "BridgeStatusMenu.swift"
            ]
        ),
        .target(name: "DjayLibrary", path: "DjayLibrary", exclude: ["README.md"]),
        .testTarget(
            name: "DjayLibraryTests",
            dependencies: ["DjayLibrary"],
            path: "DjayLibraryTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "S4BridgeTests", dependencies: ["S4Bridge"], path: "Tests"),
        .target(name: "S8Views", path: "S8Views", exclude: ["README.md"]),
        .executableTarget(name: "S8Preview", dependencies: ["S8Views", "DjayDecks", "DjayLibrary"], path: "S8Preview"),
        .testTarget(
            name: "S8ViewsTests",
            dependencies: ["S8Views"],
            path: "S8ViewsTests",
            resources: [.copy("Fixtures")]
        ),
        .target(name: "DjaySidebar", dependencies: ["S8Views"], path: "DjaySidebar"),
        .testTarget(
            name: "DjaySidebarTests",
            dependencies: ["DjaySidebar"],
            path: "DjaySidebarTests",
            resources: [.copy("Fixtures")]
        ),
        .target(name: "S8Control", dependencies: ["S8Views"], path: "S8Control"),
        .testTarget(name: "S8ControlTests", dependencies: ["S8Control"], path: "S8ControlTests"),
        .target(name: "S8Session", dependencies: ["S8Control", "S8Views"], path: "S8Session"),
        .testTarget(name: "S8SessionTests", dependencies: ["S8Session"], path: "S8SessionTests"),
        .executableTarget(
            name: "S8Host",
            dependencies: ["DjayDecks", "DjaySidebar", "S8Control", "S8Session", "S8Views"],
            path: "S8Host",
            exclude: ["README.md"]
        ),
        .target(
            name: "S8Agent",
            path: "S8App",
            exclude: [
                "App.swift", "AppDelegate.swift", "HostProcess.swift", "Info.plist", "LiveSystem.swift",
                "MappingInstaller.swift", "Preflight.swift", "RunLog.swift", "S8Preferences.swift",
                "S8Runner.swift", "StatusMenu.swift"
            ],
            sources: ["AgentControl.swift", "EvanUpgrade.swift", "NIConfiguration.swift"]
        ),
        .executableTarget(
            name: "S8App",
            dependencies: ["DjaySidebar", "S8Agent"],
            path: "S8App",
            exclude: ["AgentControl.swift", "EvanUpgrade.swift", "NIConfiguration.swift", "Info.plist"]
        ),
        .testTarget(name: "S8AppTests", dependencies: ["S8App", "S8Agent"], path: "S8AppTests"),
        // Syphon-Framework f4761677a45b8034a3c2069ec0f3d2553da81fba, Metal client and discovery only.
        .target(
            name: "Syphon",
            path: "Vendor/Syphon",
            exclude: ["LICENSE"],
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("include/Syphon"),
                .unsafeFlags(["-include", "Syphon_Prefix.pch"])
            ],
            linkerSettings: [.linkedFramework("IOSurface")]
        ),
        .target(
            name: "RigAudioRelay",
            path: "RigAudioRelay",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [
                .linkedFramework("CoreAudio"), .linkedFramework("AudioToolbox"), .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "DJRig",
            dependencies: ["S8Views", "S8Agent", "DjaySidebar", "S8Control", "DjayLibrary", "Syphon", "RigAudioRelay"],
            path: "DJRig",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "DJRigTests",
            dependencies: ["DJRig", "S8Views", "S8Agent", "DjaySidebar", "S8Control", "DjayLibrary", "RigAudioRelay"],
            path: "DJRigTests",
            resources: [.copy("Fixtures")]
        ),
        .target(
            name: "DjayDecks",
            dependencies: ["DjayLibrary", "S8Views"],
            path: "DjayDecks",
            exclude: ["README.md", "NOTICE"],
            linkerSettings: [.linkedLibrary("z")]
        ),
        .testTarget(
            name: "DjayDecksTests",
            dependencies: ["DjayDecks", "DjayLibrary", "S8Views"],
            path: "DjayDecksTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
