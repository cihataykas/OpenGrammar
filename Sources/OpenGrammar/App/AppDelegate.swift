import AppKit
import OpenGrammarCore
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let preferences = Preferences.shared
    private let permissions = Permissions.shared
    private let models = ModelManager.shared
    private let trigger = TriggerMonitor()
    private let panel = PanelController()
    private let dot = SelectionDot()
    private let lookup = LookupController()
    private let live = LiveController()
    private let capture = ScreenTextCapture()

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXElement.limitWaiting()
        makeStatusItem()
        panel.onShow = { [weak self] in
            self?.dot.hide()
            self?.lookup.close()
            self?.live.dismissCard()
        }
        lookup.onShow = { [weak self] in
            self?.dot.hide()
            self?.live.dismissCard()
        }
        lookup.isBusy = { [weak self] in
            guard let self else { return true }
            return panel.isOpen || capture.isActive
        }
        trigger.onTrigger = { [weak self] in self?.openPanel() }
        dot.isBusy = { [weak self] in self.map { $0.panel.isOpen || $0.lookup.isOpen } ?? false }
        dot.onOpen = { [weak self] in self?.panel.show($0) }
        live.isPanelOpen = { [weak self] in self.map { $0.panel.isOpen || $0.lookup.isOpen } ?? false }
        live.onOpenField = { [weak self] in self?.panel.show($0, action: .correct) }
        panel.model.onCaptureText = { [weak self] in self?.captureText() }

        permissions.onControlChange = { [weak self] access in
            Log.app.info("Control of other apps: \(String(describing: access), privacy: .public)")
            // What listens to other apps was made with the old permission. Make it anew.
            self?.dot.stop()
            self?.lookup.stop()
            self?.live.stop()
            self?.applyPreferences()
        }
        permissions.startWatching()
        models.loadIfAvailable()
        Log.app.info("Started, control of other apps: \(String(describing: self.permissions.control), privacy: .public)")
        followPreferences()
        applyPreferences()

        #if DEBUG
        if Preview.isActive { return Preview.start(self, panel) }
        #endif
        if !preferences.finishedOnboarding || !permissions.accessibility || models.state == .missing {
            showWelcome()
        }
    }

    /// Opening the app again, from Finder or Spotlight, shows its settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { preferences.finishedOnboarding ? showSettings() : showWelcome() }
        return false
    }

    // MARK: - Preferences

    private func followPreferences() {
        withObservationTracking {
            _ = (preferences.trigger, preferences.showsSelectionDot, preferences.checksWhileTyping)
            _ = (preferences.liveExclusions, preferences.dictionary, preferences.looksUpOnHold)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.applyPreferences()
                self?.followPreferences()
            }
        }
    }

    private func applyPreferences() {
        trigger.start(preferences.trigger)
        // Without the permission there is nothing to read.
        let canRead = permissions.accessibility
        if canRead, preferences.showsSelectionDot { dot.start() } else { dot.stop() }
        if canRead, preferences.looksUpOnHold { lookup.start() } else { lookup.stop() }
        if canRead, preferences.checksWhileTyping {
            live.start()
            live.reconsider()
        } else {
            live.stop()
        }
    }

    // MARK: - Panel

    private func openPanel() {
        guard !capture.isActive else { return }
        guard permissions.accessibility else {
            showWelcome()
            return
        }
        panel.toggle()
    }

    @objc private func openFromMenu() {
        // The menu has just closed. Give the app below its keyboard back first.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            openPanel()
        }
    }

    @objc private func captureText() {
        panel.close()
        lookup.close()
        dot.hide()
        guard CGPreflightScreenCaptureAccess() else {
            permissions.requestScreenRecording()
            Toast.show(String(localized: "Allow screen recording to read text from the screen"))
            return
        }
        capture.start { [weak self] text, rect in
            guard let self else { return }
            guard let text else {
                Toast.show(String(localized: "No text found there"))
                return
            }
            panel.show(
                Selection(text: text, origin: .manual, isEditable: false, rect: rect))
        }
    }

    // MARK: - Menu

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = LogoMark.menuBarImage(width: 18)
        item.button?.setAccessibilityLabel("OpenGrammar")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = add(String(localized: "Open Panel"), #selector(openFromMenu), to: menu)
        open.badge = NSMenuItemBadge(string: preferences.trigger.label)
        add(String(localized: "Read Text from Screen"), #selector(captureText), to: menu)
        menu.addItem(.separator())
        let live = add(
            String(localized: "Underline While Typing"), #selector(toggleLive), to: menu)
        live.state = preferences.checksWhileTyping ? .on : .off
        if let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
            let name = app.localizedName, preferences.checksWhileTyping
        {
            let excluded = preferences.liveExclusions.contains(id)
            let item = add(
                String(localized: "Check in \(name)"), #selector(toggleApp(_:)), to: menu)
            item.representedObject = id
            item.state = excluded ? .off : .on
        }
        menu.addItem(.separator())
        if !permissions.accessibility || models.state == .missing {
            add(String(localized: "Finish Setup…"), #selector(showWelcome), to: menu)
        }
        add(String(localized: "Settings…"), #selector(showSettings), to: menu, key: ",")
        add(
            String(localized: "Quit OpenGrammar"), #selector(NSApplication.terminate(_:)), to: menu,
            key: "q", target: NSApp)
    }

    @discardableResult
    private func add(
        _ title: String, _ action: Selector, to menu: NSMenu, key: String = "",
        target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        menu.addItem(item)
        return item
    }

    @objc private func toggleLive() { preferences.checksWhileTyping.toggle() }

    @objc private func toggleApp(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        if preferences.liveExclusions.remove(id) == nil { preferences.liveExclusions.insert(id) }
    }

    // MARK: - Windows

    @objc func showSettings() { openSettings(page: .general) }

    @discardableResult
    func openSettings(page: SettingsView.Page) -> NSWindow {
        #if DEBUG
        if Preview.isActive { settingsWindow = nil }
        #endif
        let window = settingsWindow
            ?? makeWindow(SettingsView(page: page), String(localized: "OpenGrammar Settings"))
        settingsWindow = window
        present(window)
        return window
    }

    @objc func showWelcome() {
        let view = WelcomeView { [weak self] in
            self?.preferences.finishedOnboarding = true
            self?.welcomeWindow?.close()
        }
        let window = welcomeWindow ?? makeWindow(view, "OpenGrammar")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        welcomeWindow = window
        present(window)
    }

    private func makeWindow(_ view: some View, _ title: String) -> NSWindow {
        let content = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: content)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        // The size is needed before the window can be centered.
        window.setContentSize(content.view.fittingSize)
        window.center()
        return window
    }

    private func present(_ window: NSWindow) {
        #if DEBUG
        if Preview.isActive { return Preview.place(window) }
        #endif
        // A normal app while a window is open, so it can be found with ⌘⇥.
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = NSApp.mainMenu ?? MainMenu.make()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let others = [settingsWindow, welcomeWindow].compactMap(\.self)
            .filter { $0 !== closing && $0.isVisible }
        if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Text fields need an Edit menu for their shortcuts.
private enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (title, action, key) in items {
                menu.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
            }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        submenu("OpenGrammar", [
            (String(localized: "Quit OpenGrammar"), #selector(NSApplication.terminate(_:)), "q")
        ])
        submenu(String(localized: "Edit"), [
            (String(localized: "Undo"), Selector(("undo:")), "z"),
            (String(localized: "Cut"), #selector(NSText.cut(_:)), "x"),
            (String(localized: "Copy"), #selector(NSText.copy(_:)), "c"),
            (String(localized: "Paste"), #selector(NSText.paste(_:)), "v"),
            (String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a"),
        ])
        submenu(String(localized: "Window"), [
            (String(localized: "Close"), #selector(NSWindow.performClose(_:)), "w")
        ])
        return main
    }
}
