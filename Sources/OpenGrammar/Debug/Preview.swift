#if DEBUG
import AppKit
import OpenGrammarCore
import ScreenCaptureKit
import SwiftUI

/// Goes through the screens of the app over a test background and saves a picture of each.
/// It never takes the keyboard, except for a second at the end of `self`, and the pictures only hold windows of this app.
///
///     OG_PREVIEW=/tmp/shots [OG_ONLY=settings,live,lookup,panel,mouse,self] build/OpenGrammar.app/Contents/MacOS/OpenGrammar
///
/// `OG_CASES=correct,explain` limits the panel to these texts, in both looks.
/// `OG_CONTRAST=1` puts dark glass on a light background and light glass on a dark one.
/// `OG_KEY=1` gives each window the keyboard for its picture, as macOS dims glass without it.
/// `OG_ONLY=apps` runs `AppTest` instead, and `OG_ONLY=fields` runs `FieldTest`.
enum Preview {
    static let directory = ProcessInfo.processInfo.environment["OG_PREVIEW"]
    static var isActive: Bool { directory != nil }
    /// The panel takes the keyboard as in real use, for `KeyboardTest`.
    static var givesKeyboard = false
    static let hasContrast = ProcessInfo.processInfo.environment["OG_CONTRAST"] != nil

    private static var backdrop: NSWindow?
    static var area: CGRect { backdrop?.frame ?? .zero }
    private static let card = IssueCard()
    private static let badge = IssueBadge()
    private static let overlay = UnderlineOverlay()

    static func start(_ delegate: AppDelegate, _ panel: PanelController) {
        let only = ProcessInfo.processInfo.environment["OG_ONLY"]?.split(separator: ",").map(String.init)
        if only == ["keyboard"] {
            Task {
                await KeyboardTest.run(panel)
                NSApp.terminate(nil)
            }
            return
        }
        if only == ["apps"] || only == ["fields"] {
            Task {
                if only == ["fields"] { await FieldTest.run() } else { await AppTest.run() }
                NSApp.terminate(nil)
            }
            return
        }
        makeBackdrop()
        Task {
            func wants(_ name: String) -> Bool { only?.contains(name) ?? true }
            if wants("settings") { await settings(delegate) }
            if wants("live") { await live() }
            if wants("lookup") { await lookups() }
            if wants("panel") { await panels(panel) }
            if wants("mouse") { await atMouse(panel) }
            if wants("self") { await SelfTest.run(panel) }
            NSApp.terminate(nil)
        }
    }

    private static func settings(_ delegate: AppDelegate) async {
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: look)
            AppleLookUp.pretended = true
            for page in SettingsView.Page.allCases {
                let window = delegate.openSettings(page: page)
                await capture("settings-\(page.rawValue)-\(look == .aqua ? "light" : "dark")")
                window.orderOut(nil)
            }
            delegate.showWelcome()
            await capture("welcome-\(look == .aqua ? "light" : "dark")")
            AppleLookUp.pretended = false
            await capture("welcome-settled-\(look == .aqua ? "light" : "dark")", after: 1500)
            for access in [Permissions.Access.missing, .someApps, .allowed] {
                Permissions.shared.pretend(.protectionOverride, access)
                await capture("welcome-27.3-\(access)-\(look == .aqua ? "light" : "dark")")
            }
            let general = delegate.openSettings(page: .general)
            Permissions.shared.pretend(.protectionOverride, .someApps)
            await capture("settings-27.3-\(look == .aqua ? "light" : "dark")")
            general.orderOut(nil)
            Permissions.shared.stopPretending()
            NSApp.windows.filter { $0 !== backdrop }.forEach { $0.orderOut(nil) }
        }
    }

    private static func live() async {
        let word = CGRect(x: area.minX + 90, y: area.maxY - 110, width: 46, height: 22)
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: look)
            for (index, change) in [
                TextChange(range: NSRange(location: 0, length: 5), original: "Bende",
                    replacement: "Ben de", kind: .spelling),
                TextChange(range: NSRange(location: 0, length: 5), original: "Bende geliyorum",
                    replacement: "Ben de geliyorum,", kind: .grammar),
            ].enumerated() {
                var other = change
                other.range.location = 40
                overlay.show(
                    [.init(rect: word, change: change), .init(rect: word.offsetBy(dx: 378, dy: 0), change: other)],
                    over: area)
                overlay.highlight(change)
                card.show(change, below: word)
                badge.show(count: 3, in: area)
                await capture("live-\(index)-\(look == .aqua ? "light" : "dark")")
            }
        }
        overlay.hide()
        card.hide()
        badge.hide()
    }

    private static func lookups() async {
        let lookup = LookupController()
        let cases = [
            ("english", "sunsetting", "We are sunsetting the legacy API at the end of the quarter."),
            ("turkish", "teyit", "Toplantı saatini teyit etmenizi rica ederim."),
            ("passage", "please migrate your integrations before then", nil),
        ]
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: look)
            if hasContrast {
                backdrop?.appearance = NSAppearance(named: look == .aqua ? .darkAqua : .aqua)
            }
            for (name, text, context) in cases {
                lookup.show(
                    Selection(
                        text: text, origin: .selection, context: context, isEditable: false,
                        rect: CGRect(x: area.minX + 213, y: area.maxY - 110, width: 76, height: 20)))
                if name == "english" { await capture("lookup-start-\(look == .aqua ? "light" : "dark")", after: 60) }
                while lookup.model.phase == .working { try? await Task.sleep(for: .milliseconds(50)) }
                await capture("lookup-\(name)-\(look == .aqua ? "light" : "dark")")
            }
        }
        lookup.close()
    }

    private static func panels(_ panel: PanelController) async {
        let mistakes = "yarin toplantiya bende geliyorum, herkez orda olucak"
        let english = "We are sunsetting the legacy API at the end of the quarter, so please migrate "
            + "your integrations before then."
        let cases: [(String, String, WritingAction?, String?, Bool)] = [
            ("correct", mistakes, nil, nil, true),
            ("clean", "Yarın toplantıya ben de geliyorum.", nil, nil, true),
            ("formal", mistakes, .rewrite(.formal), nil, true),
            ("casual", "Toplantı saatini teyit etmenizi rica ederim.", .rewrite(.casual), nil, true),
            ("translate", english, nil, nil, false),
            ("explain", "serendipity", nil, "It was pure serendipity that we met at the airport.", false),
            ("explain-tr", "gözden geçirmek", nil, "Raporu gözden geçirmek istiyorum.", false),
            ("ask", english, .ask("bunu kibarca reddeden bir cevap yaz", answerIn: .turkish), nil, false),
            ("long", String(repeating: mistakes + ". ", count: 12), nil, nil, true),
        ]
        let names = ProcessInfo.processInfo.environment["OG_CASES"]?.split(separator: ",").map(String.init)
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: look)
            if hasContrast {
                // The hardest background: a white page under dark glass, and the other way around.
                backdrop?.appearance = NSAppearance(named: look == .aqua ? .darkAqua : .aqua)
            }
            for (name, text, action, context, isEditable) in cases
            where names?.contains(name)
                ?? (look == .darkAqua || name == "correct" || name == "translate") {
                var selection = Selection(
                    text: text, origin: .selection, context: context, isEditable: isEditable,
                    place: WritingPlace(bundleID: "com.apple.mail"))
                selection.rect = CGRect(x: area.minX + 90, y: area.maxY - 110, width: 300, height: 20)
                selection.pid = isEditable ? ProcessInfo.processInfo.processIdentifier : nil
                panel.show(selection, action: action)
                await finish(panel)
                await capture("panel-\(name)-\(look == .aqua ? "light" : "dark")")
            }
        }
    }

    /// Without a selection the panel opens at the mouse, so the background goes there.
    private static func atMouse(_ panel: PanelController) async {
        let mouse = NSEvent.mouseLocation
        backdrop?.setFrameOrigin(CGPoint(x: mouse.x - 120, y: mouse.y - 320))
        for look in [NSAppearance.Name.darkAqua, .aqua] {
            NSApp.appearance = NSAppearance(named: look)
            if hasContrast {
                backdrop?.appearance = NSAppearance(named: look == .aqua ? .darkAqua : .aqua)
            }
            panel.show(nil)
            await capture("panel-empty-\(look == .aqua ? "light" : "dark")")
            panel.model.input = "Bunu ingilizceye nasil cevirebilirim"
            await capture("panel-typing-\(look == .aqua ? "light" : "dark")")
        }
        panel.model.run(.correct)
        await finish(panel)
        await capture("panel-typed")
        panel.model.input = "Daha kısa yaz"
        await capture("panel-question")
        panel.model.ask()
        await capture("panel-working")
        panel.close()
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame {
            backdrop?.setFrameOrigin(CGPoint(x: screen.midX - 420, y: screen.minY))
        }
        Toast.show(String(localized: "Copied. Paste it with ⌘V."))
        await capture("toast")
    }

    private static func finish(_ panel: PanelController) async {
        while panel.model.phase == .working { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Puts a window over the background, behind which nobody can type into it by accident.
    static func place(_ window: NSWindow) {
        window.setFrameOrigin(
            CGPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        window.level = .floating
        window.orderFrontRegardless()
    }

    private static func makeBackdrop() {
        let screen = NSScreen.main!.visibleFrame
        let frame = CGRect(x: screen.midX - 420, y: screen.midY - 320, width: 840, height: 640)
        let window = NSWindow(
            contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let text = String(
            repeating: "Bende geliyorum, sunumun son halini paylaşıyorum. ", count: 40)
        window.contentView = NSHostingView(
            rootView: ZStack(alignment: .topLeading) {
                Desktop()
                Text(text).font(.system(size: 16)).lineSpacing(6)
                    .padding(EdgeInsets(top: 88, leading: 90, bottom: 60, trailing: 90))
            })
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.orderFrontRegardless()
        backdrop = window
    }

    static func capture(_ name: String, after delay: Int = 450) async {
        if ProcessInfo.processInfo.environment["OG_KEY"] != nil,
            let window = NSApp.windows.last(where: { $0.isVisible && $0.canBecomeKey && $0 !== backdrop })
        {
            if !(window is NSPanel) { NSApp.activate(ignoringOtherApps: true) }
            window.makeKey()
        }
        try? await Task.sleep(for: .milliseconds(delay))
        guard let backdrop, let directory else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)
            let pid = ProcessInfo.processInfo.processIdentifier
            let rect = Screen.flip(backdrop.frame)
            guard let app = content.applications.first(where: { $0.processID == pid }),
                let display = content.displays.first(where: {
                    $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY))
                })
            else { return }
            let options = SCStreamConfiguration()
            options.sourceRect = rect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            options.width = 840
            options.height = 640
            options.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(
                    display: display, including: [app], exceptingWindows: []),
                configuration: options)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(filePath: directory).appending(path: name + ".png"))
        } catch {
            print("\(name): \(error.localizedDescription)")
        }
    }
}

/// A soft picture in the light of the day or of the night.
private struct Desktop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if Preview.hasContrast {
            Color(nsColor: .textBackgroundColor)
        } else {
            picture
        }
    }

    private var picture: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.55, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: colorScheme == .dark ? Self.night : Self.day)
    }

    private static let day = [
        Color(red: 0.60, green: 0.78, blue: 1), Color(red: 0.76, green: 0.89, blue: 1),
        Color(red: 0.72, green: 0.95, blue: 0.84), Color(red: 0.86, green: 0.90, blue: 1),
        .white, Color(red: 0.82, green: 0.94, blue: 0.96),
        Color(red: 0.90, green: 0.86, blue: 0.98), Color(red: 1, green: 0.90, blue: 0.86),
        Color(red: 1, green: 0.74, blue: 0.72),
    ]
    private static let night = [
        Color(red: 0.05, green: 0.08, blue: 0.24), Color(red: 0.12, green: 0.14, blue: 0.42),
        Color(red: 0.05, green: 0.20, blue: 0.32), Color(red: 0.16, green: 0.12, blue: 0.42),
        Color(red: 0.30, green: 0.18, blue: 0.52), Color(red: 0.10, green: 0.12, blue: 0.34),
        Color(red: 0.40, green: 0.16, blue: 0.34), Color(red: 0.78, green: 0.32, blue: 0.34),
        Color(red: 0.20, green: 0.10, blue: 0.32),
    ]
}
#endif
