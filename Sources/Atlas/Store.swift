import AppKit
import SwiftUI

enum SortOrder: String, CaseIterable, Identifiable {
    case recent = "Recently Edited", name = "Name", type = "Type"
    var id: String { rawValue }
}

@MainActor
final class ProjectStore: ObservableObject {
    @Published var projects: [Project] = []
    @Published var scanning = false
    @Published var lastScan: Date?
    /// Short confirmation shown at the bottom of the window ("LINK COPIED").
    @Published var toast: (text: String, ok: Bool)?

    func flash(_ text: String, ok: Bool = true) {
        withAnimation(.snappy) { toast = (text, ok) }
        let shown = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.toast?.text == shown { withAnimation(.snappy) { self?.toast = nil } }
        }
    }

    /// Copies a one-time login link for the project's org (sf org open --url-only).
    func copyOrgLink(_ p: Project) {
        guard let alias = p.org?.alias else { return }
        flash("GETTING LOGIN LINK…")
        Task.detached {
            let r = Actions.orgLoginURL(alias: alias, in: p.url)
            await MainActor.run {
                if let url = r.url {
                    Actions.copy(url)
                    self.flash("LOGIN LINK COPIED · paste in any browser")
                } else if r.expired {
                    self.flash("SESSION EXPIRED · run: sf org login web -a \"\(alias)\"", ok: false)
                } else {
                    self.flash("COULDN'T GET LINK · is \(alias) logged in?", ok: false)
                }
            }
        }
    }

    /// Browser profile last used per org alias ("Chrome/Profile 1", or "default").
    @Published var lastProfile: [String: String] = UserDefaults.standard.dictionary(forKey: "lastProfile") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(lastProfile, forKey: "lastProfile") }
    }

    /// Logs into the org in a chosen browser profile (nil = default browser).
    func openOrg(_ p: Project, in profile: BrowserProfile?) {
        guard let alias = p.org?.alias else { return }
        lastProfile[alias] = profile?.id ?? "default"
        flash("OPENING \(alias.uppercased())\(profile.map { " IN \($0.name.uppercased())" } ?? "")…")
        Task.detached {
            let r = Actions.orgLoginURL(alias: alias, in: p.url)
            await MainActor.run {
                if let url = r.url {
                    if let profile { BrowserProfiles.open(url, in: profile) }
                    else if let u = URL(string: url) { NSWorkspace.shared.open(u) }
                } else if r.expired {
                    self.flash("SESSION EXPIRED · run: sf org login web -a \"\(alias)\"", ok: false)
                } else {
                    self.flash("COULDN'T OPEN · is \(alias) logged in?", ok: false)
                }
            }
        }
    }

    func copyInstanceURL(_ p: Project) {
        guard let url = p.org?.instanceURL else { flash("NO INSTANCE URL · log in first", ok: false); return }
        Actions.copy(url)
        flash("INSTANCE URL COPIED")
    }
    @Published var pinned: Set<String> {
        didSet { UserDefaults.standard.set(Array(pinned), forKey: "pinned") }
    }
    @Published var roots: [URL] {
        didSet { UserDefaults.standard.set(roots.map(\.path), forKey: "roots") }
    }

    init() {
        pinned = Set(UserDefaults.standard.stringArray(forKey: "pinned") ?? [])
        let saved = UserDefaults.standard.stringArray(forKey: "roots") ?? [NSHomeDirectory()]
        roots = saved.map { URL(fileURLWithPath: $0) }
        loadIndex()   // show last session's projects instantly…
        scan()        // …then refresh them in the background
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveIndex() }
        }
    }

    // MARK: Saved index (~/Library/Application Support/Atlas/index.json)

    private struct Index: Codable { var scanned: Date; var projects: [Project] }

    private static var indexURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Atlas", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("index.json")
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: Self.indexURL),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return }
        // Drop anything deleted since the last run so stale cards never flash up.
        projects = index.projects.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        lastScan = index.scanned
    }

    /// Saves the current projects. Called after every scan and when the app quits.
    func saveIndex() {
        guard !projects.isEmpty, let data = try? JSONEncoder().encode(Index(scanned: lastScan ?? Date(), projects: projects)) else { return }
        try? data.write(to: Self.indexURL, options: .atomic)
        // Only you can read it (it lists org aliases and usernames).
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.indexURL.path)
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        let roots = self.roots
        Task.detached(priority: .userInitiated) {
            let result = Scanner().scan(roots: roots)
            await MainActor.run {
                self.projects = result
                self.scanning = false
                self.lastScan = Date()
                self.saveIndex()
            }
        }
    }

    func count(_ c: Category) -> Int { projects.filter { matches($0, c) }.count }

    func matches(_ p: Project, _ c: Category) -> Bool {
        switch c {
        case .all: true
        case .pinned: pinned.contains(p.id)
        default: p.kind.category == c
        }
    }

    func togglePin(_ p: Project) {
        if pinned.contains(p.id) { pinned.remove(p.id) } else { pinned.insert(p.id) }
    }

    func addRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Scan Folder"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !roots.contains(url) { roots.append(url) }
        scan()
    }

    func removeRoot(_ url: URL) {
        roots.removeAll { $0 == url }
        if roots.isEmpty { roots = [URL(fileURLWithPath: NSHomeDirectory())] }
        scan()
    }
}

// MARK: - Actions

enum Editor: String, CaseIterable, Identifiable {
    case vscode = "Visual Studio Code", antigravity = "Antigravity", cursor = "Cursor",
         androidStudio = "Android Studio", xcode = "Xcode"
    var id: String { rawValue }
    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var bundleID: String {
        switch self {
        case .vscode: "com.microsoft.VSCode"
        case .antigravity: "com.google.antigravity"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .androidStudio: "com.google.android.studio"
        case .xcode: "com.apple.dt.Xcode"
        }
    }
    var installed: Bool {
        appURL != nil || FileManager.default.fileExists(atPath: "/Applications/\(rawValue).app")
    }
    static var available: [Editor] { allCases.filter(\.installed) }

    /// Installed editors that make sense for this project type.
    static func options(for kind: Kind) -> [Editor] {
        available.filter { e in
            switch e {
            case .androidStudio: [.android, .gradle, .flutter].contains(kind)
            case .xcode: [.xcodeMac, .xcodeIOS, .macApp, .swiftPackage].contains(kind)
            default: true
            }
        }
    }

    /// Best editor for a project type.
    static func preferred(for kind: Kind) -> Editor {
        if kind == .android, Editor.androidStudio.installed { return .androidStudio }
        if [.xcodeMac, .xcodeIOS].contains(kind), Editor.xcode.installed { return .xcode }
        return Editor.vscode.installed ? .vscode : (available.first ?? .vscode)
    }
}

enum Actions {
    static func open(_ p: Project, in editor: Editor) {
        let app = editor.appURL ?? URL(fileURLWithPath: "/Applications/\(editor.rawValue).app")
        NSWorkspace.shared.open([p.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func reveal(_ p: Project) {
        NSWorkspace.shared.activateFileViewerSelecting([p.url])
    }

    static func copyPath(_ p: Project) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(p.url.path, forType: .string)
    }

    static func terminal(_ p: Project) {
        let term = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([p.url], withApplicationAt: term, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens a Terminal window in the project and runs a command there.
    static func runInTerminal(_ p: Project, _ command: String) {
        let script = """
        #!/bin/zsh -l
        cd \(shellQuote(p.url.path)) || exit 1
        \(command)
        """
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("atlas-\(UUID().uuidString.prefix(8)).command")
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            NSSound.beep()
        }
    }

    static func claude(_ p: Project) { runInTerminal(p, "claude") }

    /// Runs `sf org open --url-only --json` and returns the frontdoor URL (contains a session token).
    nonisolated static func orgLoginURL(alias: String, in dir: URL) -> (url: String?, expired: Bool) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-lc", "sf org open --url-only --json -o \"$1\"", "zsh", alias]
        task.currentDirectoryURL = dir
        let out = Pipe()
        task.standardOutput = out
        task.standardError = Pipe()
        guard (try? task.run()) != nil else { return (nil, false) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        // Warnings can precede the JSON; parse from the first brace.
        guard let text = String(data: data, encoding: .utf8), let start = text.firstIndex(of: "{"),
              let json = try? JSONSerialization.jsonObject(with: Data(text[start...].utf8)) as? [String: Any] else { return (nil, false) }
        if let result = json["result"] as? [String: Any], let url = result["url"] as? String { return (url, false) }
        let msg = (json["message"] as? String ?? "").lowercased()
        return (nil, msg.contains("expired") || msg.contains("refresh token"))
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func buildAndInstall(_ p: Project) { runInTerminal(p, "./build.sh") }

    static func launch(_ p: Project) {
        guard let app = p.installedApp else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
