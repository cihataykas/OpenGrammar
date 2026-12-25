#if DEBUG
import AppKit
import ApplicationServices
import OpenGrammarCore

/// Reads, replaces and underlines text in real apps. Needs the accessibility permission, and
/// takes the keyboard for about ten seconds per app, so say so before running it.
///
/// Only ever touches documents it made itself.
enum AppTest {
    private static let marker = "OpenGrammarTest"
    private static let original =
        "Yarin toplantıya bende geliyorum. Bu cümlede hata yok. Herkez orda olucak."
    private static var failures = 0

    private struct Place {
        var name: String
        var bundleID: String
        var file: String
        var content: String
    }

    private static var places: [Place] {
        func page(_ body: String) -> String {
            """
            <!doctype html><meta charset="utf-8"><title>\(marker)</title>
            <body style="font: 18px system-ui; margin: 60px">\(body)
            <script>const e = document.querySelector("#t"); e.focus()</script>
            """
        }
        let area = page("<textarea id=t rows=6 cols=60>\(original)</textarea>")
        let rich = page(
            "<div id=t contenteditable style='border: 1px solid gray; padding: 12px'>"
                + "<p>\(original)</p></div>")
        return [
            Place(name: "TextEdit", bundleID: "com.apple.TextEdit", file: "\(marker).txt", content: original),
            Place(name: "Safari textarea", bundleID: "com.apple.Safari", file: "area.html", content: area),
            Place(name: "Safari rich text", bundleID: "com.apple.Safari", file: "rich.html", content: rich),
            Place(name: "Chrome textarea", bundleID: "com.google.Chrome", file: "area.html", content: area),
            Place(name: "Chrome rich text", bundleID: "com.google.Chrome", file: "rich.html", content: rich),
        ]
    }

    private static func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
        if !passed { failures += 1 }
        print(passed ? "  PASS" : "  FAIL", name, passed ? "" : detail())
    }

    static func run() async {
        setlinebuf(stdout)
        guard AXIsProcessTrusted() else {
            print("APPTEST needs the accessibility permission")
            return
        }
        while ModelManager.shared.state == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        let folder = FileManager.default.temporaryDirectory.appending(path: marker)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before = NSWorkspace.shared.frontmostApplication
        for place in places {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: place.bundleID)
            else { continue }
            print(place.name)
            let file = folder.appending(path: place.file)
            try? place.content.write(to: file, atomically: true, encoding: .utf8)
            await test(place, file: file, app: app)
        }
        before?.activate()
        print(failures == 0 ? "APPTEST OK" : "APPTEST \(failures) FAILED")
    }

    private static func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let limit = clock.now + .seconds(seconds)
        while clock.now < limit {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return done()
    }

    private static func isOurs(_ app: NSRunningApplication) -> Bool {
        let title = AXElement.application(app.processIdentifier)
            .element(kAXFocusedWindowAttribute)?.string(kAXTitleAttribute)
        return title?.contains(marker) == true
    }

    private static func test(_ place: Place, file: URL, app url: URL) async {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        guard let app = try? await NSWorkspace.shared.open(
            [file], withApplicationAt: url, configuration: configuration)
        else {
            check("opens", false)
            return
        }
        var field: AXElement?
        let ready = await wait(8) {
            guard NSWorkspace.shared.frontmostApplication == app, isOurs(app) else { return false }
            field = SelectionReader.focusedElement(in: app)
            return field?.isEditableText == true && field?.value?.contains("bende") == true
        }
        guard ready, let field else {
            check(
                "finds the field", false,
                "front: \(NSWorkspace.shared.frontmostApplication == app), ours: \(isOurs(app)), "
                    + "role: \(field?.role ?? "none")")
            return
        }
        func text() -> String { field.value ?? "" }
        func range(_ part: String) -> NSRange { (text() as NSString).range(of: part) }

        // The panel's way: read the selection and put a result in its place.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("clipboard before", forType: .string)
        field.setRange(kAXSelectedTextRangeAttribute, range("bende geliyorum"))
        try? await Task.sleep(for: .milliseconds(150))
        let selection = try? await SelectionReader.read()
        check("reads the selection", selection?.text == "bende geliyorum", selection?.text ?? "nil")
        check("knows where it is", (selection?.rect?.width ?? 0) > 20)
        if let selection {
            let outcome = await TextReplacer.replace(selection, with: "ben de geliyorum")
            check("replaces it", outcome == .replaced)
            check(
                "text after replacing",
                await wait(1) { text().contains("toplantıya ben de geliyorum. Bu") }, text())
        }
        check(
            "gives the clipboard back",
            NSPasteboard.general.string(forType: .string) == "clipboard before")

        // Live underlines, and a click on one of the corrections.
        let live = LiveController()
        live.start()
        func found() -> [String] { live.issues.map { "\($0.original)→\($0.replacement)" } }
        let isMarked = await wait(10) {
            found().contains("Yarin→Yarın") && found().contains("Herkez→Herkes") && !live.marks.isEmpty
        }
        check("underlines mistakes", isMarked, "\(found()), \(live.marks.count) marks")
        check(
            "marks have a sensible size",
            live.marks.allSatisfy { $0.rect.width > 8 && $0.rect.width < 200 && $0.rect.height < 60 })
        if let issue = live.issues.first(where: { $0.original == "Herkez" }) {
            live.apply(issue)
            check(
                "corrects a marked word",
                await wait(2) { text().contains("Herkes") && !text().contains("Herkez") }, text())
            check("removes its mark", await wait(1) { !found().contains("Herkez→Herkes") })
        }
        live.stop()
        try? await Task.sleep(for: .milliseconds(500))
        // Closes only what was opened here.
        if NSWorkspace.shared.frontmostApplication == app, isOurs(app) { Keyboard.pressCommand("w") }
        try? await Task.sleep(for: .milliseconds(400))
    }
}
#endif
