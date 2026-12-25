import Foundation
import OpenGrammarCore
import OpenGrammarEngine

/// Gets the model onto the Mac and into memory, and runs requests on it.
@Observable
final class ModelManager {
    static let shared = ModelManager()

    enum State: Equatable {
        case missing
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    private(set) var state: State
    let choice = ModelChoice.standard
    private let engine = WritingEngine()
    private var work: Task<Void, Never>?
    private var pressure: (any DispatchSourceMemoryPressure)?

    private init() {
        state = ModelChoice.standard.localDirectory == nil ? .missing : .loading
    }

    /// Loads the model if it is on disk. Does not download anything.
    func loadIfAvailable() {
        guard work == nil, state != .ready, let directory = choice.localDirectory else { return }
        unloadedAt = nil
        work = Task {
            await load(directory)
            work = nil
        }
        watchMemory()
    }

    func download() {
        guard work == nil else { return }
        state = .downloading(0)
        work = Task {
            do {
                let directory = try await engine.download(choice) { fraction in
                    Task { @MainActor in
                        if case .downloading(let shown) = self.state, fraction > shown {
                            self.state = .downloading(fraction)
                        }
                    }
                }
                await load(directory)
            } catch is CancellationError {
                state = .missing
            } catch {
                Log.engine.error("Download: \(error.localizedDescription)")
                state = .failed(error.localizedDescription)
            }
            work = nil
        }
        watchMemory()
    }

    func cancelDownload() {
        work?.cancel()
    }

    private func load(_ directory: URL) async {
        state = .loading
        do {
            try await engine.load(from: directory)
            state = .ready
            Log.engine.info("Model ready")
            await warmUp()
        } catch {
            Log.engine.error("Load: \(error.localizedDescription)")
            state = .failed(error.localizedDescription)
        }
    }

    /// Prepares the requests that come first, so they answer without delay.
    private func warmUp() async {
        let preferences = Preferences.shared
        for language in preferences.expectedLanguages {
            let prompt = PromptBuilder.prompt(for: .correct, text: "a", language: language)
            try? await engine.warmUp(prompt)
        }
        let native = preferences.nativeLanguage
        try? await engine.warmUp(
            PromptBuilder.prompt(for: .translate(to: native), text: "a", language: nil))
        // Words of the user's own language are explained in another way than foreign ones.
        for language in [native, nil] {
            try? await engine.warmUp(
                PromptBuilder.prompt(
                    for: .explain(in: native), text: "a", language: language, context: "a word"))
        }
    }

    /// Several gigabytes are a lot when the Mac runs short. Let go, and load again when needed.
    private func watchMemory() {
        guard pressure == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                let manager = ModelManager.shared
                guard manager.state == .ready else { return }
                Log.engine.notice("Memory is short, unloading the model")
                manager.state = .loading
                manager.unloadedAt = .now
                Task { await manager.engine.unload() }
            }
        }
        source.activate()
        pressure = source
    }

    /// Set while the model is on disk but was taken out of memory.
    private var unloadedAt: ContinuousClock.Instant?

    /// Waits until the model can answer.
    private func waitUntilReady() async throws {
        while true {
            if unloadedAt != nil { loadIfAvailable() }
            switch state {
            case .ready: return
            case .missing, .downloading: throw EngineError.notLoaded
            case .failed(let message): throw ModelFailure(message: message)
            case .loading: try await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    struct ModelFailure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    // MARK: - Requests

    struct Answer {
        var text: String
        /// Whether the text was too long to be worked on as a whole.
        var isPartial = false
    }

    /// Runs an action and hands over the text so far after every new piece.
    ///
    /// Long texts are worked on in parts.
    func run(
        _ action: WritingAction, on text: String, language: Language?, context: String? = nil,
        onUpdate: (String) -> Void
    ) async throws -> Answer {
        try await waitUntilReady()
        let dictionary = Preferences.shared.dictionary
        let isWhole = switch action {
        case .explain, .ask: true
        case .correct, .rewrite, .translate: false
        }
        let chunks = isWhole ? [String(text.prefix(12_000))] : TextChunker.chunks(text)
        var finished = ""
        var isPartial = isWhole && text.count > 12_000
        for chunk in chunks {
            // A question can do without a text.
            if chunk.isBlank, !isWhole {
                finished += chunk
                continue
            }
            let prompt = PromptBuilder.prompt(
                for: action, text: chunk.trimmingCharacters(in: .whitespacesAndNewlines),
                language: language, protectedTerms: dictionary.terms(in: chunk), context: context)
            var raw = ""
            for try await event in engine.stream(prompt) {
                guard case .text(let piece) = event else {
                    if case .finished(let stats) = event, stats.outputTokens >= prompt.maxTokens {
                        isPartial = true
                    }
                    continue
                }
                raw += piece
                onUpdate(finished + OutputCleaner.clean(raw, original: chunk))
            }
            try Task.checkCancellation()
            if isWhole {
                finished += OutputCleaner.clean(raw, original: chunk)
            } else if action == .correct, chunks.count > 1,
                !Correction.isPlausible(raw, for: chunk)
            {
                // Better an uncorrected paragraph than a wrong one inside a long text.
                finished += chunk
            } else {
                finished += OutputCleaner.replacement(raw, for: chunk)
            }
            onUpdate(finished)
        }
        return Answer(text: finished, isPartial: isPartial)
    }

    /// Checks one sentence while the user is typing. Gives way to requests from the panel.
    func check(_ sentence: String, language: Language?) async throws -> Correction {
        if let unloadedAt, unloadedAt.duration(to: .now) > .seconds(60) {
            // The shortage has had time to pass.
            loadIfAvailable()
        }
        guard state == .ready else { throw CancellationError() }
        let dictionary = Preferences.shared.dictionary
        let prompt = PromptBuilder.prompt(
            for: .correct, text: sentence, language: language,
            protectedTerms: dictionary.terms(in: sentence))
        let (output, _) = try await engine.complete(prompt, priority: .background)
        guard Correction.isPlausible(output, for: sentence) else {
            return Correction(original: sentence, changes: [])
        }
        return Correction(original: sentence, modelOutput: output, dictionary: dictionary)
    }
}
