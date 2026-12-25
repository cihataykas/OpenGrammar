// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OpenGrammar",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "OpenGrammar", targets: ["OpenGrammar"]),
        .executable(name: "opengrammar-eval", targets: ["opengrammar-eval"]),
    ],
    dependencies: [
        // Pure logic: prompts, diffing, language detection, dictionary. No UI, no model.
        .package(path: "Core"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "1.0.2"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.4.0"),
    ],
    targets: [
        // On-device inference with MLX.
        .target(
            name: "OpenGrammarEngine",
            dependencies: [
                .product(name: "OpenGrammarCore", package: "Core"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]
        ),
        // The menu bar app.
        .executableTarget(
            name: "OpenGrammar",
            dependencies: [
                .product(name: "OpenGrammarCore", package: "Core"), "OpenGrammarEngine",
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // Runs the quality and speed cases in Evals/ through the same engine the app uses.
        .executableTarget(
            name: "opengrammar-eval",
            dependencies: [
                .product(name: "OpenGrammarCore", package: "Core"), "OpenGrammarEngine",
            ]
        ),
    ]
)
