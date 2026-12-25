import Foundation

/// What the user most likely wants from a selection, so the panel opens with an answer.
public enum Intent {
    public static func firstAction(
        for text: String, isEditable: Bool, language: Language?,
        native: Language, second: Language
    ) -> WritingAction {
        if TextShape.isSingleTerm(text) { return .explain(in: native) }
        if isEditable { return .correct }
        if let language, language != native { return .translate(to: native) }
        return .explain(in: native)
    }

    /// Foreign text goes to the user's own language, their own text to the second one.
    public static func translationTarget(
        from language: Language?, native: Language, second: Language
    ) -> Language {
        language == native ? second : native
    }
}
