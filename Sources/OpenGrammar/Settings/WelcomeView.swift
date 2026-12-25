import SwiftUI

/// The first start: one permission, one download, one shortcut.
struct WelcomeView: View {
    var finish: () -> Void
    @Bindable private var preferences = Preferences.shared
    private var permissions: Permissions { .shared }
    private var manager: ModelManager { .shared }

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Welcome to OpenGrammar").font(.system(size: 24, weight: .bold))
                Text("Correct, translate and understand text in any app. Everything stays on this Mac.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            Form {
                PermissionRow(
                    title: "Accessibility",
                    detail: "To read selected text and put the result back.",
                    isGranted: permissions.accessibility
                ) {
                    permissions.requestAccessibility()
                }
                ModelRow()
                LabeledContent("Select text anywhere, then press") {
                    TriggerPicker(trigger: $preferences.trigger)
                }
                if AppleLookUpNote.isNeeded { AppleLookUpNote() }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            Button(action: finish) {
                Text("Start").frame(width: 150)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .disabled(!permissions.accessibility || manager.state != .ready)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 28)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .task { await AppleLookUp.shared.watch() }
    }
}
