import SwiftUI

@main
struct AtlasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = ProjectStore()

    init() { Neo.registerFonts() }

    var body: some Scene {
        WindowGroup("Atlas") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1100, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Rescan Projects") { store.scan() }.keyboardShortcut("r")
                Button("Add Folder to Scan…") { store.addRoot() }.keyboardShortcut("o")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `Atlas --dump` prints what the scanner finds (handy for checking detection).
        if CommandLine.arguments.contains("--dump") {
            let start = Date()
            for p in Scanner().scan(roots: [URL(fileURLWithPath: NSHomeDirectory())]) {
                let org = p.org.map { " org=\($0.alias)[\($0.envLabel ?? "?")]" } ?? ""
                let stats = p.stats.map { " apex=\($0.classes) lwc=\($0.lwc) flows=\($0.flows) obj=\($0.objects)" } ?? ""
                print("\(p.kind.label.padding(toLength: 20, withPad: " ", startingAt: 0)) \(p.name) | \(p.displayPath)\(org)\(stats) branch=\(p.branch ?? "-") app=\(p.installedApp?.lastPathComponent ?? "-") tags=\(p.tags)")
            }
            print(String(format: "scan took %.2fs", Date().timeIntervalSince(start)))
            exit(0)
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // No title bar, so let people drag the window by its background.
        DispatchQueue.main.async { NSApp.windows.forEach { $0.isMovableByWindowBackground = true } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
