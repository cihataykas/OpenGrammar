import MLX
import MLXLMCommon

/// Generates answers that mostly repeat a known text, such as corrections.
///
/// The model usually takes one step per token. Here it looks at a whole stretch of the expected
/// text in one step, and everything up to the first token it would write differently is done.
struct DraftedIterator {
    private let model: any LanguageModel
    private let cache: [any KVCache]
    private let expected: [Int]
    /// How far the answer is in the expected text.
    private var position = 0
    /// Tokens the model has not seen yet: first the end of the prompt, then its last choice.
    private var waiting: [Int]
    private var ready: [Int] = []
    private var remaining: Int
    /// How many expected tokens the next step looks at.
    private var stretch = Self.longStep

    /// Steps get much slower beyond 8 and again beyond 32 tokens (measured on an M1 Pro).
    private static let shortStep = 8
    private static let longStep = 32
    /// How far a correction may skip ahead in the expected text.
    private static let reach = 8
    /// Between choices this close, what the writer wrote stays.
    private static let tie: Float = 0.1
    /// The cache must be able to take back this many tokens.
    static let rewind = longStep

    init(
        prompt: [Int], expected: [Int], model: any LanguageModel, cache: [any KVCache], maxTokens: Int
    ) {
        self.model = model
        self.cache = cache
        self.expected = expected
        remaining = maxTokens
        waiting = prompt
        // Only the state is needed for the start of a long prompt, not the answers to it.
        while waiting.count > Self.longStep {
            let count = min(256, waiting.count - Self.longStep / 2)
            _ = model(Self.batch(waiting.prefix(count)), cache: cache)
            eval(cache.flatMap(\.state))
            waiting.removeFirst(count)
        }
    }

    mutating func next() -> Int? {
        guard remaining > 0 else { return nil }
        remaining -= 1
        if ready.isEmpty { advance() }
        return ready.removeFirst()
    }

    private mutating func advance() {
        let draft = Array(expected[position...].prefix(max(0, stretch - waiting.count)))
        let logits = model(Self.batch(waiting + draft), cache: cache)[0, (waiting.count - 1)..., 0...]
        let choices = Self.choices(logits, draft: draft)
        let accepted = zip(draft, choices).prefix { $0 == $1 }.count
        let choice = choices[accepted]

        let rejected = draft.count - accepted
        if rejected > 0 { cache.forEach { _ = $0.trim(rejected) } }
        ready = draft.prefix(accepted) + [choice]
        waiting = [choice]
        position += accepted

        if let found = expected[position...].prefix(Self.reach).firstIndex(of: choice) {
            position = found + 1
            stretch = rejected == 0 ? Self.longStep : Self.shortStep
        } else if accepted > 0 || stretch == Self.longStep {
            // The first difference most likely stands for one expected token.
            position = min(position + 1, expected.count)
            stretch = Self.shortStep
        } else {
            // The model is writing something else. Wait until it is back in the text.
            stretch = 0
        }
    }

    /// The model's first choice after each token of the draft and after the token before it.
    private static func choices(_ logits: MLXArray, draft: [Int]) -> [Int] {
        var best = argMax(logits, axis: -1).asType(.int32)
        if !draft.isEmpty {
            let written = MLXArray(draft.map(Int32.init))
            let rows = logits[..<draft.count]
            let lead = rows.max(axis: -1) - takeAlong(rows, written[0..., .newAxis], axis: -1)[0..., 0]
            best = concatenated([
                which(lead .<= tie, written, best[..<draft.count]), best[draft.count...],
            ])
        }
        return best.asArray(Int32.self).map(Int.init)
    }

    private static func batch(_ tokens: some Sequence<Int>) -> MLXArray {
        MLXArray(tokens.map(Int32.init))[.newAxis]
    }
}
