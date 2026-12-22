// swift-tools-version: 5.9
import PackageDescription

// Compile the same logic as the app without requiring iOS frameworks or a simulator.
let package = Package(
    name: "PulseCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(
            name: "PulseCore",
            path: "Sources",
            exclude: [
                "App", "Views", "Resources",
                "Services/AudioPlayerService.swift", "Services/AudioSessionManager.swift",
                "Services/MicrophonePipeline.swift", "Services/SignalDetectorService.swift",
                "Services/ConfirmationTone.swift"
            ],
            sources: [
                "Models/Track.swift", "Models/DetectorSettings.swift",
                "Services/PlaylistStore.swift", "Services/PulseGestureRecognizer.swift",
                "Services/PulseCalibration.swift", "Services/InterruptionState.swift"
            ]
        ),
        .testTarget(name: "PulseCoreTests", dependencies: ["PulseCore"], path: "Tests")
    ]
)
