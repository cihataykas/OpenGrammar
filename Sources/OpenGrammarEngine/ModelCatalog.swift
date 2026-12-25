import Foundation

/// A model the engine can run, pinned to one exact revision.
public struct ModelChoice: Hashable, Sendable {
    public let id: String
    public let revision: String
    public let name: String
    /// Approximate download size in bytes, shown before the user starts the download.
    public let downloadSize: Int64

    public init(id: String, revision: String, name: String, downloadSize: Int64) {
        self.id = id
        self.revision = revision
        self.name = name
        self.downloadSize = downloadSize
    }

    /// The model the app uses. See docs/model-choice.md for how it was picked.
    public static let standard = ModelChoice(
        id: "mlx-community/gemma-4-e4b-it-4bit",
        revision: "475b9088d29754a3379866cf5aeb6b41acd313c2",
        name: "Gemma 4 E4B", downloadSize: 5_180_000_000)

    /// The folder with the complete model, if it has been downloaded before.
    /// It lives in the cache that all Hugging Face tools share.
    public var localDirectory: URL? {
        let folder = Self.cacheDirectory
            .appending(path: "models--" + id.replacingOccurrences(of: "/", with: "--"))
            .appending(path: "snapshots").appending(path: revision)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let hasWeights = files.contains { $0.hasSuffix(".safetensors") }
        let isComplete = ["config.json", "tokenizer.json"].allSatisfy { name in
            // The snapshot holds links to the files, which exist once a file is complete.
            FileManager.default.fileExists(atPath: folder.appending(path: name).path)
        } && files.filter { $0.hasSuffix(".safetensors") }.allSatisfy {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
        }
        return hasWeights && isComplete ? folder : nil
    }

    static var cacheDirectory: URL {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["HF_HUB_CACHE"] { return URL(filePath: path) }
        if let path = environment["HF_HOME"] { return URL(filePath: path).appending(path: "hub") }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".cache/huggingface/hub")
    }
}
