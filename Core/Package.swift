// swift-tools-version: 6.2
import PackageDescription

// Kept apart from the app so its tests run in seconds, without building MLX.
let package = Package(
    name: "OpenGrammarCore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "OpenGrammarCore", targets: ["OpenGrammarCore"])],
    targets: [
        .target(name: "OpenGrammarCore"),
        .testTarget(name: "OpenGrammarCoreTests", dependencies: ["OpenGrammarCore"]),
    ]
)
