import AppKit
import ApplicationServices
import OpenGrammarCore

/// A thin, typed layer over the accessibility C API.
nonisolated struct AXElement: Hashable, @unchecked Sendable {
    let ref: AXUIElement

    init(_ ref: AXUIElement) { self.ref = ref }

    static func application(_ pid: pid_t) -> AXElement {
        AXElement(AXUIElementCreateApplication(pid))
    }

    /// A busy app must not freeze ours. The setting on the system-wide element is the one
    /// for all others.
    static func limitWaiting() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.4)
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(ref, &pid) == .success ? pid : nil
    }

    /// Whether key presses go to this element when its app is in front.
    var hasKeyboard: Bool {
        guard let pid else { return false }
        return AXElement.application(pid).element(kAXFocusedUIElementAttribute) == self
    }

    static func == (a: AXElement, b: AXElement) -> Bool { CFEqual(a.ref, b.ref) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(ref)) }

    // MARK: Reading

    func raw(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    func string(_ attribute: String) -> String? {
        let value = raw(attribute)
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    func bool(_ attribute: String) -> Bool? { raw(attribute) as? Bool }

    func element(_ attribute: String) -> AXElement? {
        guard let value = raw(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return AXElement(value as! AXUIElement)
    }

    func range(_ attribute: String) -> NSRange? {
        guard let value = raw(attribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0,
            range.length >= 0
        else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    func parameterized(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            ref, attribute as CFString, parameter, &value)
        return status == .success ? value : nil
    }

    func parameterized(_ attribute: String, at point: CGPoint) -> CFTypeRef? {
        var point = point
        return AXValueCreate(.cgPoint, &point).flatMap { parameterized(attribute, $0) }
    }

    private func rect(from value: CFTypeRef?) -> CGRect? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    func isSettable(_ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(ref, attribute as CFString, &settable) == .success
            && settable.boolValue
    }

    // MARK: Writing

    @discardableResult
    func set(_ attribute: String, _ value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(ref, attribute as CFString, value)
    }

    @discardableResult
    func setRange(_ attribute: String, _ range: NSRange) -> Bool {
        var value = CFRange(location: range.location, length: range.length)
        guard let boxed = AXValueCreate(.cfRange, &value) else { return false }
        return set(attribute, boxed) == .success
    }

    // MARK: Text

    var role: String? { string(kAXRoleAttribute) }
    var subrole: String? { string(kAXSubroleAttribute) }

    /// What is needed to walk through the inside of an element, with a single question.
    var contents: (role: String?, value: String?, children: [AXElement]) {
        let names = [kAXRoleAttribute, kAXValueAttribute, kAXChildrenAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(ref, names, [], &values) == .success,
            let values = values as? [AnyObject], values.count == 3
        else { return (nil, nil, []) }
        return (
            values[0] as? String, values[1] as? String,
            (values[2] as? [AXUIElement] ?? []).map(AXElement.init)
        )
    }
    var parent: AXElement? { element(kAXParentAttribute) }
    var children: [AXElement] {
        (raw(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(AXElement.init)
    }
    var value: String? { string(kAXValueAttribute) }
    var selectedText: String? { string(kAXSelectedTextAttribute) }
    var selectedRange: NSRange? { range(kAXSelectedTextRangeAttribute) }

    /// The length of the text without fetching it.
    var characterCount: Int? { raw(kAXNumberOfCharactersAttribute) as? Int }
    /// Whether the element can say what is selected in it.
    var describesText: Bool { selectedRange != nil }

    var isSecure: Bool { string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole }

    /// A text field or text area the user can type in.
    var isEditableText: Bool {
        guard let role, !isSecure else { return false }
        let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
        return textRoles.contains(role) && isSettable(kAXValueAttribute)
    }

    func string(for range: NSRange) -> String? {
        var value = CFRange(location: range.location, length: range.length)
        guard let boxed = AXValueCreate(.cfRange, &value) else { return nil }
        return parameterized(kAXStringForRangeParameterizedAttribute, boxed) as? String
    }

    /// Where a piece of the text is on screen, in screen coordinates with the origin top left.
    func bounds(for range: NSRange) -> CGRect? {
        var value = CFRange(location: range.location, length: range.length)
        guard let boxed = AXValueCreate(.cfRange, &value) else { return nil }
        let rect = rect(from: parameterized(kAXBoundsForRangeParameterizedAttribute, boxed))
        guard let rect, rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// The selection on a web page outside of text fields.
    var markerSelection: (text: String, bounds: CGRect?)? {
        guard let markers = raw("AXSelectedTextMarkerRange"),
            let text = parameterized("AXStringForTextMarkerRange", markers) as? String,
            !text.isEmpty
        else { return nil }
        let rect = rect(from: parameterized("AXBoundsForTextMarkerRange", markers))
        return (text, rect)
    }

    /// The innermost element at a point on the screen, with the origin top left.
    func element(at point: CGPoint) -> AXElement? {
        var found: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(ref, Float(point.x), Float(point.y), &found)
        return status == .success ? found.map(AXElement.init) : nil
    }

    /// Which character is at a point. Only text of macOS itself can tell.
    func position(at point: CGPoint) -> Int? {
        guard let value = parameterized(kAXRangeForPositionParameterizedAttribute, at: point),
            CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else {
            return nil
        }
        return range.location
    }

    /// The word at a point on a web page, and the sentence around it.
    func markerWord(at point: CGPoint) -> (text: String, bounds: CGRect, sentence: String?)? {
        guard let marker = parameterized("AXTextMarkerForPosition", at: point) else { return nil }
        for side in ["AXLeftWord", "AXRightWord"] {
            guard let word = parameterized("\(side)TextMarkerRangeForTextMarker", marker),
                let text = (parameterized("AXStringForTextMarkerRange", word) as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                text.contains(where: \.isLetter),
                let bounds = rect(from: parameterized("AXBoundsForTextMarkerRange", word)),
                bounds.contains(point)
            else { continue }
            let sentence = parameterized("AXSentenceTextMarkerRangeForTextMarker", marker)
                .flatMap { parameterized("AXStringForTextMarkerRange", $0) as? String }
            // At the start of a line WebKit can leave out the last letter.
            let words = sentence.map { WordSplitter.words(in: $0).map(\.text) } ?? []
            let whole = words.contains(text) ? text : words.first { $0.hasPrefix(text) } ?? text
            return (whole, bounds, sentence)
        }
        return nil
    }

    /// Frame in screen coordinates with the origin top left.
    var frame: CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let p = raw(kAXPositionAttribute), let s = raw(kAXSizeAttribute),
            CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
            AXValueGetValue(p as! AXValue, .cgPoint, &position),
            AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    /// The part of the element that is on screen, cut off by the scroll areas around it.
    var visibleFrame: CGRect? {
        guard var visible = frame else { return nil }
        var current = parent
        for _ in 0..<24 {
            guard let ancestor = current, let role = ancestor.role else { break }
            if [kAXScrollAreaRole, "AXWebArea", kAXWindowRole].contains(role),
                let frame = ancestor.frame, frame.width > 0, frame.height > 0
            {
                visible = visible.intersection(frame)
            }
            if role == kAXWindowRole { break }
            current = ancestor.parent
        }
        return visible.isNull ? nil : visible
    }
}

nonisolated enum Screen {
    /// Accessibility counts from the top left of the main display, AppKit from the bottom left.
    static func flip(_ rect: CGRect) -> CGRect {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}
