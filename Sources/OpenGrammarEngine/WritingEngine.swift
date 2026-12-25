import Foundation
import HuggingFace
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import OpenGrammarCore
import Synchronization
import Tokenizers

public enum EngineError: LocalizedError {
    case notLoaded

    public var errorDescription: String? { "The language model is not loaded yet." }
}

/// What a finished request cost, for the evaluation tool and the debug log.
public struct GenerationStats: Sendable {
    public var promptTokens = 0
    public var reusedTokens = 0
    public var outputTokens = 0
    public var firstToken: Duration = .zero
    public var total: Duration = .zero
}

public enum GenerationEvent: Sendable {
    /// A new piece of the answer.
    case text(String)
    case finished(GenerationStats)
}

/// Owns the model and runs one request at a time.
///
/// Requests the user is waiting for come first: they interrupt background checks,
/// which then throw `CancellationError` and can be tried again later.
public actor WritingEngine {
    public enum Priority: Sendable { case background, interactive }

    // Generation blocks its thread, so it gets a queue of its own.
    private let queue = DispatchSerialQueue(label: "com.cihataykas.opengrammar.engine", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    private var context: ModelContext?
    private var stopTokens: Set<Int> = []
    /// Evaluated prompt beginnings, one per system prompt.
    private var prefixes: [String: Prefix] = [:]
    private var prefixOrder: [String] = []
    private let maxPrefixes = 8

    /// Interactive requests that are waiting or running.
    private nonisolated let interactiveCount = Mutex(0)

    private struct Prefix {
        var tokens: [Int]
        var cache: [any KVCache]
    }

    public init() {}

    public var isLoaded: Bool { context != nil }

    // MARK: - Loading

    /// Downloads the model if it is not on disk yet.
    public nonisolated func download(
        _ model: ModelChoice, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard let repository = Repo.ID(rawValue: model.id) else { throw URLError(.badURL) }
        return try await HubClient().downloadSnapshot(
            of: repository, revision: model.revision,
            matching: ["*.safetensors", "*.json", "*.jinja"],
            progressHandler: { @MainActor in progress($0.fractionCompleted) })
    }

    public func load(from directory: URL) async throws {
        unload()
        let loaded = try await LLMModelFactory.shared.load(
            from: directory, using: #huggingFaceTokenizerLoader())
        var stop = loaded.configuration.eosTokenIds
        if let end = loaded.tokenizer.eosTokenId { stop.insert(end) }
        for token in loaded.configuration.extraEOSTokens {
            if let id = loaded.tokenizer.convertTokenToId(token) { stop.insert(id) }
        }
        stopTokens = stop
        context = loaded
        Memory.cacheLimit = 256 * 1024 * 1024
    }

    public func unload() {
        context = nil
        prefixes = [:]
        prefixOrder = []
        Memory.clearCache()
    }

    // MARK: - Generating

    public nonisolated func stream(
        _ prompt: Prompt, priority: Priority = .interactive
    ) -> AsyncThrowingStream<GenerationEvent, Error> {
        if priority == .interactive { interactiveCount.withLock { $0 += 1 } }
        return AsyncThrowingStream { continuation in
            let task = Task {
                defer {
                    if priority == .interactive { interactiveCount.withLock { $0 -= 1 } }
                }
                do {
                    let stats = try await self.run(prompt, priority: priority) {
                        continuation.yield(.text($0))
                    }
                    continuation.yield(.finished(stats))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The whole answer at once.
    public nonisolated func complete(
        _ prompt: Prompt, priority: Priority = .interactive
    ) async throws -> (text: String, stats: GenerationStats) {
        var text = ""
        var stats = GenerationStats()
        for try await event in stream(prompt, priority: priority) {
            switch event {
            case .text(let piece): text += piece
            case .finished(let result): stats = result
            }
        }
        try Task.checkCancellation()
        return (text, stats)
    }

    private nonisolated func checkInterrupted(_ priority: Priority) throws {
        try Task.checkCancellation()
        if priority == .background, interactiveCount.withLock({ $0 > 0 }) {
            throw CancellationError()
        }
    }

    private func run(
        _ prompt: Prompt, priority: Priority, emit: (String) -> Void
    ) throws -> GenerationStats {
        try checkInterrupted(priority)
        guard let context else { throw EngineError.notLoaded }
        let clock = ContinuousClock()
        let start = clock.now
        var stats = GenerationStats()

        let tokens = try tokenize(prompt, context: context)
        let prefix = try prefix(for: prompt, context: context)
        let reused = prefix.flatMap { tokens.starts(with: $0.tokens) ? $0 : nil }
        let rest = Array(tokens.dropFirst(reused?.tokens.count ?? 0))
        let cache =
            try reused?.cache.map { $0.copy() } ?? makeCache(context.model)
        stats.promptTokens = tokens.count
        stats.reusedTokens = reused?.tokens.count ?? 0

        try checkInterrupted(priority)
        var nextToken: () -> Int?
        if let expected = prompt.expected, prompt.temperature == 0 {
            var iterator = DraftedIterator(
                prompt: rest,
                expected: context.tokenizer.encode(text: expected, addSpecialTokens: false),
                model: context.model, cache: cache, maxTokens: prompt.maxTokens)
            nextToken = { iterator.next() }
        } else {
            var iterator = try TokenIterator(
                input: LMInput(tokens: MLXArray(rest)), model: context.model, cache: cache,
                parameters: GenerateParameters(
                    maxTokens: prompt.maxTokens, temperature: prompt.temperature))
            nextToken = { iterator.next() }
        }
        var detokenizer = NaiveStreamingDetokenizer(tokenizer: context.tokenizer)
        // Leave no work running on the GPU stream, also when the request is interrupted.
        defer { Stream.defaultStream.synchronize() }

        while let token = autoreleasepool(invoking: nextToken) {
            if stats.outputTokens == 0 { stats.firstToken = clock.now - start }
            if stopTokens.contains(token) { break }
            stats.outputTokens += 1
            detokenizer.append(token: token)
            if let piece = detokenizer.next(), !piece.isEmpty { emit(piece) }
            try checkInterrupted(priority)
        }
        if let piece = detokenizer.finish() { emit(piece) }
        stats.total = clock.now - start
        return stats
    }

    private func tokenize(_ prompt: Prompt, context: ModelContext) throws -> [Int] {
        try context.tokenizer.applyChatTemplate(
            messages: [
                ["role": "system", "content": prompt.system],
                ["role": "user", "content": prompt.user],
            ],
            tools: nil,
            additionalContext: ["enable_thinking": false])
    }

    /// The evaluated part of the prompt that is the same on every request with this
    /// system prompt. It is found by comparing two prompts that differ only in the text.
    private func prefix(for prompt: Prompt, context: ModelContext) throws -> Prefix? {
        // Most requests begin with the text, some with the sentence it is from.
        let start = prompt.user.hasPrefix("<text>\n") ? "<text>\n" : ""
        let key = prompt.system + start
        if let known = prefixes[key] {
            prefixOrder.removeAll { $0 == key }
            prefixOrder.append(key)
            return known
        }
        var first = prompt
        var second = prompt
        first.user = start + "A"
        second.user = start + "Z"
        let a = try tokenize(first, context: context)
        let b = try tokenize(second, context: context)
        let shared = Array(zip(a, b).prefix { $0 == $1 }.map(\.0))
        guard shared.count > 16 else { return nil }

        let cache = try makeCache(context.model)
        _ = try TokenIterator(
            input: LMInput(tokens: MLXArray(shared)), model: context.model,
            cache: cache, parameters: GenerateParameters(maxTokens: 1, temperature: 0))
        eval(cache.flatMap(\.state))

        let prefix = Prefix(tokens: shared, cache: cache)
        prefixes[key] = prefix
        prefixOrder.append(key)
        if prefixOrder.count > maxPrefixes { prefixes[prefixOrder.removeFirst()] = nil }
        return prefix
    }

    /// The model's own cache, with room to take back the tokens of a draft.
    private func makeCache(_ model: any LanguageModel) throws -> [any KVCache] {
        try model.newCache(parameters: nil).map { cache in
            guard let window = (cache as? RotatingKVCache)?.maxSize else { return cache }
            return RotatingKVCache(maxSize: window, rewindCapacity: DraftedIterator.rewind)
        }
    }

    /// Evaluates the fixed part of a prompt ahead of time so the first real request is fast.
    public func warmUp(_ prompt: Prompt) throws {
        guard let context else { return }
        _ = try prefix(for: prompt, context: context)
    }
}
