import OpenGrammarCore
import SwiftUI

/// One piece of glass: the answer, what can be done with the text, and a field to type in.
struct PanelView: View {
    @Bindable var model: PanelModel
    var onResize: (CGSize) -> Void
    @FocusState private var isTyping: Bool

    static let width: CGFloat = 600
    private static let rowHeight: CGFloat = 44
    private static let inset: CGFloat = 8

    @Namespace private var drop
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Self.inset) {
            if hasAnswer { answer }
            HStack(spacing: 0) {
                choices
                if !hasAnswer { logo.padding(.horizontal, 14) }
            }
            field
        }
        .padding(Self.inset)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: Style.panelRadius))
        .padding(Style.shadowMargin)
        .onGeometryChange(for: CGSize.self, of: \.size) { onResize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { isTyping = true }
    }

    // MARK: - Answer

    private var needsModel: Bool {
        switch model.modelState {
        case .ready, .loading: false
        default: true
        }
    }

    private var hasAnswer: Bool { model.hasAnswer || needsModel }

    private var answer: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                if let notice = model.notice { NoticeRow(text: notice) }
                if model.isPartial {
                    NoticeRow(text: String(localized: "The text is too long, so this covers only a part of it."))
                }
                if needsModel { ModelRow() } else { result }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // In the middle of the first row, whatever that is.
            logo
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var logo: some View {
        LogoMark().frame(width: 20, height: 26).foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var result: some View {
        if let action = model.action {
            VStack(alignment: .leading, spacing: 8) {
                ResultHeader(model: model, action: action)
                if let asked = model.asked {
                    Text(asked.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 13.5)).foregroundStyle(.primary.opacity(0.75))
                        .lineLimit(2)
                }
                switch model.phase {
                case .failed(let message):
                    Text(message).font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                default:
                    ResultText(model: model)
                }
            }
        }
    }

    // MARK: - Choices

    private var choices: some View {
        HStack(spacing: 0) {
            // The space left over goes evenly between them, however long the words are.
            choice(String(localized: "Correct"), model.action == .correct) { model.run(.correct) }
            Spacer(minLength: 0)
            choice(String(localized: "Translate"), isTranslating) { model.translate() }
            Spacer(minLength: 0)
            choice(String(localized: "Explain"), isExplaining) { model.explain() }
            Spacer(minLength: 0)
            Divider().frame(height: 18)
            ForEach(Tone.allCases) { tone in
                Spacer(minLength: 0)
                choice(tone.label, model.action?.tone == tone, mark: isTranslating ? "tone" : "choice") {
                    model.choose(tone)
                }
            }
        }
        .opacity(model.hasText ? 1 : 0.55)
        .animation(reducesMotion ? nil : .snappy(duration: 0.28), value: model.action)
        .disabled(!model.hasText)
    }

    private func choice(
        _ title: String, _ isSelected: Bool, mark: String = "choice", run: @escaping () -> Void
    ) -> some View {
        Button(action: run) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background {
                    // One capsule that slides from choice to choice, as in a tab bar. The tone
                    // of a translation has a second one.
                    if isSelected {
                        Capsule().fill(.fill.secondary).matchedGeometryEffect(id: mark, in: drop)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(HoverButtonStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isTranslating: Bool {
        if case .translate = model.action { true } else { false }
    }

    private var isExplaining: Bool {
        if case .explain = model.action { true } else { false }
    }

    // MARK: - Field

    private var field: some View {
        HStack(alignment: .bottom, spacing: 12) {
            TextField("", text: $model.input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .foregroundStyle(Color.primary)
                .lineLimit(1...8)
                .focused($isTyping)
                .accessibilityLabel(prompt)
                .background(alignment: .leading) {
                    // The hint of the field itself is too dark on glass.
                    if model.input.isEmpty {
                        Text(prompt).font(.system(size: 15)).foregroundStyle(.primary.opacity(0.65))
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 13)
            Group {
                if model.input.isBlank {
                    if model.hasText { hint("⇥", "Tone") }
                    hint("esc", "Close")
                }
                if model.isManual, model.input.isBlank { captureButton }
                mainButton
            }
            .frame(height: Self.rowHeight)
        }
        .padding(.leading, 16)
        .padding(.trailing, 5)
        .background(.fill.tertiary, in: .rect(cornerRadius: Style.panelRadius - Self.inset))
    }

    private var prompt: String {
        model.hasText && model.input.isBlank
            ? String(localized: "Ask something, or say how to change it")
            : String(localized: "Type a text or ask something")
    }

    private var captureButton: some View {
        Button {
            model.onCaptureText?()
        } label: {
            Image(systemName: "text.viewfinder").font(.system(size: 15))
                .frame(width: 28, height: 28)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Read text from the screen")
        .accessibilityLabel("Read text from the screen")
    }

    /// Does what ↩ does: ask, replace or copy.
    private var mainButton: some View {
        let asks = !model.input.isBlank
        let copies = !asks && model.phase == .done && !model.replacesOnReturn
        let isReady = asks || model.phase == .done
        let name = asks ? String(localized: "Ask")
            : copies ? String(localized: "Copy") : String(localized: "Replace")
        let button = Button {
            model.confirm()
        } label: {
            Image(systemName: asks ? "arrow.up" : copies ? "doc.on.doc" : "return")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 30, height: 30)
        }
        return Group {
            // Without color until there is something to do.
            if isReady {
                button.buttonStyle(.borderedProminent)
            } else {
                button.buttonStyle(.borderless)
            }
        }
        .buttonBorderShape(.circle)
        .controlSize(.mini)
        .disabled(!isReady)
        .help(name)
        .accessibilityLabel(name)
    }

    private func hint(_ key: String, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            KeyHint(key: key)
            Text(label).font(.system(size: 11.5))
        }
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

/// Leaves the look to the label, apart from a light answer to the mouse.
private struct HoverButtonStyle: ButtonStyle {
    var isSelected: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { if isHovered, !isSelected { Capsule().fill(.fill.quaternary) } }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { isHovered = $0 }
    }
}

// MARK: - Parts

private struct ResultHeader: View {
    var model: PanelModel
    var action: WritingAction

    var body: some View {
        HStack(spacing: 7) {
            if model.phase == .working {
                ProgressView().controlSize(.mini)
            } else if let icon {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            if case .translate(let target, _) = action {
                Menu {
                    ForEach(Language.allCases) { language in
                        Button(language.displayName()) { model.translate(to: language) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(target.displayName())
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            } else {
                Text(title)
            }
            Spacer()
            // Without a way to replace, copying is what the main button does.
            if model.replacesOnReturn { Button("Copy") { model.copyAndClose() } }
            if model.canReplace {
                Button {
                    model.replace()
                } label: {
                    HStack(spacing: 6) {
                        Text("Replace")
                        KeyHint(key: model.replacesOnReturn && model.input.isBlank ? "↩" : "⌘↩")
                    }
                }
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .font(.system(size: 13, weight: .medium))
        // More than secondary: dark glass over a white page is a middle grey.
        .foregroundStyle(.primary.opacity(0.75))
        .frame(height: 26)
    }

    private var isClean: Bool { model.phase == .done && model.correction?.isClean == true }

    private var icon: String? {
        if case .failed = model.phase { return "exclamationmark.triangle.fill" }
        return isClean ? "checkmark.circle.fill" : nil
    }

    private var iconColor: Color {
        if case .failed = model.phase { return .orange }
        return isClean ? .green : .secondary
    }

    private var title: String {
        if case .failed = model.phase { return String(localized: "That did not work") }
        if model.phase == .working, model.modelState == .loading {
            return String(localized: "Loading the language model…")
        }
        switch action {
        case .correct:
            guard model.phase == .done, let correction = model.correction else {
                return String(localized: "Checking…")
            }
            if correction.isClean { return String(localized: "No mistakes found") }
            return String(localized: "\(correction.changes.count) corrections")
        case .rewrite(let tone): return tone.label
        case .explain: return String(localized: "Meaning")
        case .ask: return String(localized: "Answer")
        case .translate(let target, _): return target.displayName()
        }
    }
}

private struct ResultText: View {
    var model: PanelModel
    @State private var height: CGFloat = 25

    private static let maxHeight: CGFloat = 320

    var body: some View {
        ScrollView {
            text
                .font(.system(size: 17, weight: .medium))
                .lineSpacing(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                // Room for the marks, which are a little wider than their words.
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(height, 25), Self.maxHeight))
        .padding(.horizontal, -5)
        .environment(\.openURL, OpenURLAction { url in
            if let index = Int(url.host() ?? ""), let changes = model.correction?.changes,
                changes.indices.contains(index)
            {
                model.toggle(changes[index])
            }
            return .handled
        })
    }

    @ViewBuilder private var text: some View {
        if let correction = model.correction, !correction.isClean {
            marked(correction)
                .tint(.primary)
                .roundedMarks(Style.mark)
                .help("Click a correction to undo it")
        } else {
            Text(isMeaning ? Self.meaning(model.output) : AttributedString(model.output))
                .foregroundStyle(.primary.opacity(model.phase == .working ? 0.6 : 1))
                .textSelection(.enabled)
        }
    }

    private var isMeaning: Bool { if case .explain = model.action { true } else { false } }

    /// The meaning stands out, the example and the similar words below it step back.
    private static func meaning(_ output: String) -> AttributedString {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true)
        var text = AttributedString(lines.first ?? "")
        for line in lines.dropFirst() {
            var part = AttributedString("\n" + line)
            part.font = .system(size: 14)
            part.foregroundColor = .primary.opacity(0.85)
            text += part
        }
        return text
    }

    /// The corrected text with its changes marked. A click on a mark takes the change back.
    private func marked(_ correction: Correction) -> Text {
        let source = correction.original as NSString
        var parts: [Text] = []
        var position = 0
        for (index, change) in correction.changes.enumerated() {
            let between = source.substring(
                with: NSRange(location: position, length: change.range.location - position))
            parts.append(Self.spaced(between))
            let isDeclined = model.declined.contains(change)
            var shown = change.replacement
            if isDeclined || shown.isBlank { shown = change.original }
            var piece = AttributedString(shown)
            piece.link = URL(string: "change://\(index)")
            var isMarked = false
            if isDeclined {
                piece.foregroundColor = .secondary
                piece.underlineStyle = Text.LineStyle(pattern: .dot, color: .secondary)
            } else if change.replacement.isBlank {
                piece.strikethroughStyle = Text.LineStyle(pattern: .solid, color: .red)
                piece.foregroundColor = .secondary
            } else {
                piece.foregroundColor = .primary
                isMarked = true
            }
            let part = Text(piece)
            parts.append(isMarked ? part.customAttribute(RoundedMark()) : part)
            position = NSMaxRange(change.range)
        }
        parts.append(Self.spaced(source.substring(from: position)))
        return Self.joined(parts[...])
    }

    /// The text between two marks, with wider spaces next to them so the marks do not touch.
    private static func spaced(_ between: String) -> Text {
        var text = AttributedString(between)
        for index in [text.characters.indices.first, text.characters.indices.last] {
            guard let index, text.characters[index] == " " else { continue }
            text[index..<text.characters.index(after: index)].kern = between.count == 1 ? 6 : 4
        }
        return Text(text)
    }

    /// Joined by halves, so that a long text does not become hundreds of texts in each other.
    private static func joined(_ parts: ArraySlice<Text>) -> Text {
        guard parts.count > 1 else { return parts.first ?? Text(verbatim: "") }
        let middle = parts.startIndex + parts.count / 2
        return Text("\(joined(parts[..<middle]))\(joined(parts[middle...]))")
    }
}

private struct NoticeRow: View {
    var text: String

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown in place of a result while the model is not on this Mac yet.
struct ModelRow: View {
    private var manager: ModelManager { .shared }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu").font(.system(size: 18))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                switch manager.state {
                case .downloading(let fraction):
                    Text("Downloading the language model")
                    ProgressView(value: fraction)
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
                case .failed(let message):
                    Text("The language model could not be loaded")
                    Text(message).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                case .loading:
                    Text("Loading the language model…")
                case .ready:
                    Text("\(manager.choice.name) is ready")
                    Text("Runs on this Mac only. Nothing you write leaves it.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                case .missing:
                    Text("The language model is not on this Mac yet")
                    Text("\(manager.choice.name), \(size) once. After that, everything works offline.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 13, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            switch manager.state {
            case .missing:
                Button("Download") { manager.download() }.buttonStyle(.borderedProminent)
            case .failed:
                Button("Try again") { manager.download() }.buttonStyle(.borderedProminent)
            case .downloading:
                Button("Cancel") { manager.cancelDownload() }.buttonStyle(.bordered)
            case .loading: ProgressView().controlSize(.small)
            case .ready:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .font(.system(size: 18))
            }
        }
    }

    private var size: String {
        manager.choice.downloadSize.formatted(.byteCount(style: .file))
    }
}

extension Tone {
    var label: String {
        switch self {
        case .formal: String(localized: "Formal")
        case .neutral: String(localized: "Natural")
        case .casual: String(localized: "Casual")
        case .concise: String(localized: "Shorter")
        }
    }
}
