import OpenGrammarCore
import SwiftUI

/// A word and what it means, without any of the other things the panel can do.
struct LookupCard: View {
    var model: PanelModel
    var onResize: (CGSize) -> Void

    static let width: CGFloat = 340

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                LogoMark().frame(width: 17, height: 17).foregroundStyle(.secondary)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    .accessibilityHidden(true)
            }
            switch model.modelState {
            case .ready, .loading: meaning
            default: ModelRow()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(width: Self.width, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: Style.cardRadius))
        .fixedSize(horizontal: false, vertical: true)
        .padding(Style.shadowMargin)
        .onGeometryChange(for: CGSize.self, of: \.size) { onResize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var title: String {
        let text = model.selection?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return TextShape.isSingleTerm(text) ? text : String(localized: "Meaning")
    }

    private var lines: [String] {
        model.output.split(whereSeparator: \.isNewline).map(String.init)
    }

    @ViewBuilder private var meaning: some View {
        if case .failed(let message) = model.phase {
            Text(message).font(.system(size: 13)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if lines.isEmpty {
            HStack(spacing: 7) {
                ProgressView().controlSize(.mini)
                if model.modelState == .loading { Text("Loading the language model…") }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(height: 20)
        } else {
            // The meaning stands out, the example and the similar words below it step back.
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.system(size: index == 0 ? 15 : 13, weight: index == 0 ? .medium : .regular))
                    .foregroundStyle(.primary.opacity(index == 0 ? 1 : 0.8))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
