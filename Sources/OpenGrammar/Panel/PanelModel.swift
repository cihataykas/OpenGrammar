import AppKit
import OpenGrammarCore
import OpenGrammarEngine

/// What the panel shows, and what its buttons do.
@Observable
final class PanelModel {
    enum Phase: Equatable {
        case empty
        case working
        case done
        case failed(String)
    }

    private(set) var selection: Selection?
    private(set) var phase: Phase = .empty
    private(set) var action: WritingAction?
    private(set) var output = ""
    private(set) var correction: Correction?
    /// Corrections the user turned down by clicking on them.
    private(set) var declined: Set<TextChange> = []
    /// The answer does not cover the whole text, so it must not replace it.
    private(set) var isPartial = false
    private(set) var language: Language?
    private(set) var notice: String?
    /// What is in the text field: a question or a wish, or without a selection also a text.
    var input = ""
    /// The text that was typed for one of the choices when nothing was selected.
    private var typed: String?
    /// What the user typed last, to be seen above its answer.
    private(set) var asked: String?
    var translationTarget = Language.english

    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onCaptureText: (() -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let manager = ModelManager.shared
    @ObservationIgnored private let preferences = Preferences.shared

    var modelState: ModelManager.State { manager.state }
    var isManual: Bool { selection == nil }
    /// Whether there is something the choices can work on.
    var hasText: Bool { source != nil }
    /// Whether the answer takes up space.
    var hasAnswer: Bool { action != nil || notice != nil || isPartial }
    var suggestedTone: Tone { selection?.place.map(preferences.tones.tone) ?? .neutral }

    /// The text that would be put back or copied.
    var result: String {
        guard let correction else { return output }
        return TextDiff.apply(
            correction.changes.filter { !declined.contains($0) }, to: correction.original)
    }

    /// Whether ↩ puts the result into the app, or copies it.
    var replacesOnReturn: Bool {
        guard phase == .done, canReplace, let action else { return false }
        return action.producesReplacement
    }

    var canReplace: Bool {
        guard phase == .done, !isPartial, let selection, selection.pid != nil else { return false }
        guard selection.isEditable, let action else { return false }
        if case .explain = action { return false }
        return result != selection.text
    }

    // MARK: - Opening

    func open(_ selection: Selection?, action first: WritingAction? = nil, notice: String? = nil) {
        reset()
        self.notice = notice
        guard let selection else { return }
        self.selection = selection
        language = TextShape.language(of: selection.text, expected: preferences.expectedLanguages)
        translationTarget = Intent.translationTarget(
            from: language, native: preferences.nativeLanguage, second: preferences.secondLanguage)
        run(
            first
                ?? Intent.firstAction(
                    for: selection.text,
                    isEditable: selection.isEditable
                        && (selection.isEditableForSure || language == preferences.nativeLanguage),
                    language: language,
                    native: preferences.nativeLanguage, second: preferences.secondLanguage))
    }

    func reset() {
        work?.cancel()
        work = nil
        selection = nil
        phase = .empty
        action = nil
        output = ""
        correction = nil
        declined = []
        isPartial = false
        language = nil
        notice = nil
        input = ""
        typed = nil
        asked = nil
    }

    // MARK: - Running

    /// The text the choices work on: the selection, or without one what was typed, or else the
    /// answer to a question.
    private var source: String? {
        if let selection { return selection.text }
        if !input.isBlank { return input }
        return typed ?? answer
    }

    private var answer: String? { phase == .done && !output.isBlank ? output : nil }

    /// One of the choices.
    func run(_ action: WritingAction) {
        guard let source else { return }
        if selection == nil {
            typed = source
            input = ""
            // A corrected text shows for itself what was typed.
            asked = action == .correct ? nil : source
        }
        start(action, on: source)
    }

    private func start(_ action: WritingAction, on text: String) {
        if selection == nil {
            language = TextShape.language(of: text, expected: preferences.expectedLanguages)
        }
        work?.cancel()
        self.action = action
        output = ""
        correction = nil
        declined = []
        isPartial = false
        phase = .working
        let language = language
        let context = selection?.context
        work = Task {
            do {
                let final = try await manager.run(
                    action, on: text, language: language, context: context
                ) { if !Task.isCancelled { output = $0 } }
                try Task.checkCancellation()
                output = final.text
                isPartial = final.isPartial
                if action == .correct {
                    correction = Correction(
                        original: text, modelOutput: final.text, dictionary: preferences.dictionary)
                }
                phase = .done
            } catch is CancellationError {
                // Another request took over.
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func translate(to target: Language) {
        translationTarget = target
        run(.translate(to: target))
    }

    func translate() {
        if isManual, let source {
            translationTarget = Intent.translationTarget(
                from: TextShape.language(of: source, expected: preferences.expectedLanguages),
                native: preferences.nativeLanguage, second: preferences.secondLanguage)
        }
        run(.translate(to: translationTarget))
    }

    func explain() { run(.explain(in: preferences.nativeLanguage)) }

    /// Asks what is in the text field, about the text if there is one.
    func ask() {
        let request = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        input = ""
        var text = source ?? ""
        // "Shorter", "without the last sentence": about what is on screen now.
        if phase == .done, action?.producesReplacement == true { text = result }
        asked = isManual ? request : nil
        start(.ask(request, answerIn: preferences.nativeLanguage), on: text)
    }

    /// ⇥ goes through the tones, starting with the one that fits this app.
    func nextTone(backwards: Bool = false) {
        guard source != nil else { return }
        guard case .rewrite(let current) = action,
            let index = Tone.allCases.firstIndex(of: current)
        else {
            run(.rewrite(suggestedTone))
            return
        }
        let count = Tone.allCases.count
        run(.rewrite(Tone.allCases[(index + (backwards ? count - 1 : 1)) % count]))
    }

    func toggle(_ change: TextChange) {
        if declined.remove(change) == nil { declined.insert(change) }
    }

    // MARK: - Using the result

    /// ↩: ask if a question is typed, else use the result.
    func confirm() {
        if input.isBlank { useResult() } else { ask() }
    }

    /// Puts the result back or copies it, whichever fits.
    private func useResult() {
        if replacesOnReturn {
            replace()
        } else if phase == .done {
            copyAndClose()
        }
    }

    func replace() {
        guard canReplace, let selection else { return }
        let text = result
        if case .rewrite(let tone) = action, let place = selection.place {
            // Next time this app gets the tone the user really uses here.
            preferences.tones.set(tone, for: place)
        }
        onClose?()
        Task {
            if await TextReplacer.replace(selection, with: text) == .copied {
                Toast.show(String(localized: "Copied. Paste it with ⌘V."))
            }
        }
    }

    func copy() {
        guard phase == .done else { return }
        Clipboard.copy(result)
    }

    func copyAndClose() {
        copy()
        onClose?()
        Toast.show(String(localized: "Copied"))
    }
}
