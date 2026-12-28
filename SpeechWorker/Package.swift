// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SpeechWorker",
    platforms: [.macOS(.v14)],
    dependencies: [
        // FluidAudio 0.18.8, pinned to its commit. NemoTextProcessing reads out prices and other numbers.
        .package(url: "https://github.com/FluidInference/FluidAudio.git",
                 revision: "7e73ea3099706a21cf06e478c4440d1e9cdd0830", traits: ["TTS", "NemoTextProcessing"]),
    ],
    targets: [
        .executableTarget(name: "SpeechWorker", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
    ]
)
