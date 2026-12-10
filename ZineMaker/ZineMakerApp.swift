import SwiftUI

@main
struct ZineMakerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Start with a blank zine rather than the system Open panel.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }

    var body: some Scene {
        DocumentGroup(newDocument: ZineDocument()) { file in
            ContentView(document: file.$document)
        }
        .defaultSize(width: 1280, height: 800)
        .commands { ZineCommands() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        replaceLaunchOpenPanel(attemptsLeft: 30)
    }

    /// SwiftUI's DocumentGroup presents an Open panel at launch. Dismiss that one panel
    /// and start a blank zine instead (unless a document was restored or opened).
    private func replaceLaunchOpenPanel(attemptsLeft: Int) {
        let controller = NSDocumentController.shared
        guard controller.documents.isEmpty else { return }
        if let panel = NSApp.windows.compactMap({ $0 as? NSOpenPanel }).first(where: { $0.isVisible }) {
            panel.cancel(nil)
            controller.newDocument(nil)
            return
        }
        guard attemptsLeft > 0 else {
            controller.newDocument(nil)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.replaceLaunchOpenPanel(attemptsLeft: attemptsLeft - 1)
        }
    }
}

private struct ZineFocusedKey: FocusedValueKey {
    typealias Value = Binding<ZineData>
}

extension FocusedValues {
    var zine: Binding<ZineData>? {
        get { self[ZineFocusedKey.self] }
        set { self[ZineFocusedKey.self] = newValue }
    }
}

struct ZineCommands: Commands {
    @FocusedValue(\.zine) private var zine

    var body: some Commands {
        CommandGroup(replacing: .printItem) {
            Button("Print…") {
                if let zine { ZinePrinter.print(zine.wrappedValue) }
            }
            .keyboardShortcut("p")
            .disabled(zine == nil)

            Button("Export PDF…") {
                if let zine { ZinePrinter.exportPDF(zine.wrappedValue) }
            }
            .keyboardShortcut("e")
            .disabled(zine == nil)
        }
    }
}
