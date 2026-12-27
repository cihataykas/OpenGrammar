import AppKit
import OpenGrammarCore
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case general, live, tones, dictionary, model
        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .live: "While typing"
            case .tones: "Tones"
            case .dictionary: "Dictionary"
            case .model: "Language model"
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .live: "pencil.line"
            case .tones: "textformat"
            case .dictionary: "character.book.closed"
            case .model: "cpu"
            }
        }
    }

    @State var page: Page? = .general

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { item in
                Label(item.title, systemImage: item.icon)
            }
            .frame(minWidth: 190)
            .navigationSplitViewColumnWidth(min: 190, ideal: 190, max: 190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form {
                switch page ?? .general {
                case .general: GeneralPage()
                case .live: LivePage()
                case .tones: TonesPage()
                case .dictionary: DictionaryPage()
                case .model: ModelPage()
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 780)
        .frame(minHeight: 480, idealHeight: 540, maxHeight: .infinity)
    }
}

// MARK: - General

private struct GeneralPage: View {
    @Bindable private var preferences = Preferences.shared
    private var permissions: Permissions { .shared }

    var body: some View {
        Section("Opening the panel") {
            LabeledContent("Keyboard") { TriggerPicker(trigger: $preferences.trigger) }
            Toggle("Show a dot next to text selected with the mouse", isOn: $preferences.showsSelectionDot)
            Toggle("Open at login", isOn: $preferences.opensAtLogin)
        }
        Section {
            Toggle("Look up a word by holding the mouse button on it", isOn: $preferences.looksUpOnHold)
                .task { await AppleLookUp.shared.watch() }
            if AppleLookUpNote.isNeeded { AppleLookUpNote() }
        } footer: {
            Text("Shows what it means in that sentence, an example and similar words. Selected text works too.")
        }
        Section {
            languagePicker("My language", $preferences.nativeLanguage)
            languagePicker("Translate my language to", $preferences.secondLanguage)
        } header: {
            Text("Languages")
        } footer: {
            Text("Other languages are translated to your language, and explanations are written in it.")
        }
        Section("Permissions") {
            ControlRow(alwaysOpensSettings: true)
            PermissionRow(
                title: "Screen recording", detail: "Only to read text from a part of the screen you mark.",
                access: permissions.screenRecording ? .allowed : .missing
            ) {
                permissions.requestScreenRecording()
                permissions.openScreenRecordingSettings()
            }
        }
    }

    private func languagePicker(
        _ title: LocalizedStringKey, _ selection: Binding<Language>
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(Language.allCases) { Text($0.displayName()).tag($0) }
        }
    }
}

/// The permission to read and change text in other apps, under the name this macOS gives it.
struct ControlRow: View {
    var alwaysOpensSettings = false
    private var permissions: Permissions { .shared }

    var body: some View {
        PermissionRow(
            title: title, detail: "To read selected text and put the result back.", note: note,
            access: permissions.control
        ) {
            if permissions.control == .missing { permissions.requestAccessibility() }
            if alwaysOpensSettings || permissions.control == .someApps
                || permissions.controlSetting == .protectionOverride
            {
                permissions.openAccessibilitySettings()
            }
        }
    }

    private var title: LocalizedStringKey {
        switch permissions.controlSetting {
        case .accessibility: "Accessibility"
        case .deviceControl: "Device Control and Data Access"
        case .protectionOverride: "System & App Protection Override"
        }
    }

    private var note: Text? {
        switch permissions.control {
        case .missing where permissions.controlSetting == .protectionOverride:
            Text("In System Settings, click +, choose OpenGrammar and then “Override System Protections”. macOS shows a few warnings to confirm.")
        case .someApps:
            Text("OpenGrammar only works in the apps you chose. For all apps, choose “Override System Protections” in System Settings.")
        default: nil
        }
    }
}

struct PermissionRow: View {
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    var note: Text?
    var access: Permissions.Access
    var allow: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                note?.font(.callout).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
            Spacer()
            switch access {
            case .allowed:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).labelStyle(.iconOnly).font(.title3)
            case .someApps:
                Label("Allowed for some apps", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).labelStyle(.iconOnly).font(.title3)
                Button("Change…", action: allow)
            case .missing:
                Button("Allow…", action: allow).buttonStyle(.borderedProminent)
            }
        }
    }
}

/// Two taps of a modifier key, or any shortcut the user presses.
struct TriggerPicker: View {
    @Binding var trigger: Trigger
    @State private var recorder: Any?

    var body: some View {
        HStack(spacing: 8) {
            Picker("Keyboard", selection: modifier) {
                ForEach(Trigger.Modifier.allCases) {
                    Text(verbatim: $0.tapLabel).tag(Trigger.Modifier?.some($0))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Toggle(isOn: Binding { recorder != nil || isShortcut } set: { _ in
                recorder == nil ? record() : stop()
            }) {
                if recorder != nil {
                    Text("Press a shortcut…")
                } else if case .shortcut(_, _, let label) = trigger {
                    Text(label)
                } else {
                    Text("Other…")
                }
            }
            .toggleStyle(.button)
        }
        .onDisappear(perform: stop)
    }

    private var modifier: Binding<Trigger.Modifier?> {
        Binding {
            if recorder == nil, case .doubleTap(let modifier) = trigger { modifier } else { nil }
        } set: {
            stop()
            if let modifier = $0 { trigger = .doubleTap(modifier) }
        }
    }

    private var isShortcut: Bool { if case .shortcut = trigger { true } else { false } }

    private func record() {
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.control, .option, .command, .shift])
            if event.keyCode == 53, flags.isEmpty {
                stop()
                return nil
            }
            // Without ⌃, ⌥ or ⌘ the shortcut would swallow a key needed for typing.
            guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
            trigger = .shortcut(
                keyCode: UInt32(event.keyCode), modifiers: flags.rawValue,
                label: Self.label(event, flags))
            stop()
            return nil
        }
    }

    private func stop() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
    }

    private static func label(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> String {
        var label = ""
        for modifier in Trigger.Modifier.allCases where flags.contains(modifier.flag) {
            label += modifier.symbol
        }
        let names: [UInt16: String] = [
            49: "␣", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        let key = names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        return label + key
    }
}

// MARK: - While typing

private struct LivePage: View {
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        Section {
            Toggle("Underline mistakes while I type", isOn: $preferences.checksWhileTyping)
        } footer: {
            Text("Rest the mouse on an underlined word to see the correction. Everything is checked on this Mac.")
        }
        Section("Never check in") {
            ForEach(installed, id: \.self) { key in
                HStack {
                    PlaceLabel(key: key)
                    Spacer()
                    RemoveButton { preferences.liveExclusions.remove(key) }
                }
            }
            AddAppButton { preferences.liveExclusions.insert($0) }
        }
        .disabled(!preferences.checksWhileTyping)
    }

    /// The list also holds apps that are not on this Mac. They would only be in the way here.
    private var installed: [String] {
        preferences.liveExclusions.filter { PlaceLabel.isSite($0) || PlaceLabel.url(of: $0) != nil }
            .sorted { PlaceLabel.name(of: $0).lowercased() < PlaceLabel.name(of: $1).lowercased() }
    }
}

// MARK: - Tones

private struct TonesPage: View {
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        Section {
            ForEach(keys, id: \.self) { key in
                HStack {
                    PlaceLabel(key: key)
                    Spacer()
                    Picker("", selection: binding(key)) {
                        ForEach(Tone.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    if ToneRules.defaults[key] == nil {
                        RemoveButton { preferences.tones.reset(key: key) }
                    }
                }
            }
            AddAppButton { preferences.tones.set(.neutral, forKey: $0) }
        } footer: {
            Text("The first tone ⇥ offers in each app. When you use another tone somewhere, it is remembered.")
        }
    }

    /// Apps on this Mac, all sites, and whatever the user has set.
    private var keys: [String] {
        let known = ToneRules.defaults.keys.filter { PlaceLabel.isSite($0) || PlaceLabel.url(of: $0) != nil }
        return Set(known).union(preferences.tones.chosen.keys)
            .sorted { PlaceLabel.name(of: $0).lowercased() < PlaceLabel.name(of: $1).lowercased() }
    }

    private func binding(_ key: String) -> Binding<Tone> {
        Binding {
            preferences.tones.chosen[key] ?? ToneRules.defaults[key] ?? .neutral
        } set: {
            preferences.tones.set($0, forKey: key)
        }
    }
}

// MARK: - Dictionary

private struct DictionaryPage: View {
    @Bindable private var preferences = Preferences.shared
    @State private var word = ""

    var body: some View {
        Section {
            HStack {
                TextField("New word", text: $word, prompt: Text("Name, brand or term"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(word.isBlank)
            }
            ForEach(preferences.dictionary.terms, id: \.self) { term in
                HStack {
                    Text(verbatim: term)
                    Spacer()
                    RemoveButton { preferences.dictionary.remove(term) }
                }
            }
            if preferences.dictionary.terms.isEmpty {
                Text("No words yet").foregroundStyle(.secondary)
            }
        } footer: {
            Text("These words are never corrected or translated.")
        }
    }

    private func add() {
        preferences.dictionary.add(word)
        word = ""
    }
}

// MARK: - Model

private struct ModelPage: View {
    var body: some View {
        Section { ModelRow() } footer: {
            Text("The model file is kept in ~/.cache/huggingface and shared with other local AI tools.")
        }
    }
}

// MARK: - Parts

struct PlaceLabel: View {
    var key: String

    var body: some View {
        HStack(spacing: 8) {
            if let url = Self.url(of: key) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 20, height: 20)
            } else {
                Image(systemName: Self.isSite(key) ? "globe" : "app.dashed")
                    .foregroundStyle(.secondary).frame(width: 20, height: 20)
            }
            Text(verbatim: Self.name(of: key))
        }
    }

    static func url(of key: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: key)
    }

    static func name(of key: String) -> String {
        guard let url = url(of: key) else { return key }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }

    /// Sites end in a top-level domain, bundle identifiers begin with one.
    static func isSite(_ key: String) -> Bool {
        guard url(of: key) == nil, let last = key.split(separator: ".").last else { return false }
        return ["com", "org", "net", "io", "app", "dev", "co", "tr", "me"].contains(last)
            && !["com", "org", "net", "ru", "company", "dev"].contains(key.split(separator: ".").first)
    }
}

private struct RemoveButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove")
    }
}

private struct AddAppButton: View {
    var add: (String) -> Void

    var body: some View {
        Button("Add an app…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(filePath: "/Applications")
            guard panel.runModal() == .OK, let url = panel.url,
                let id = Bundle(url: url)?.bundleIdentifier
            else { return }
            add(id)
        }
    }
}
