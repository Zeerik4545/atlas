import AppKit
import Darwin
import SwiftUI

// Claude Code chats: every session transcript under ~/.claude/projects, listed and resumable.
//
// Transcripts are JSONL files, one per session, in a folder named after the directory the
// session was started from. They can be tens of MB, so the index reads only the small metadata
// lines (titles, prompt markers, cost) plus the first prompt, and caches the result by file size
// and date. The cache keeps titles and dates only, never conversation text.

struct ClaudeChat: Identifiable, Codable, Hashable, Sendable {
    let id: String              // session id (file name)
    let file: String            // transcript path
    let folder: String          // directory the session was started in (resume runs here)
    var title: String
    var prompts: Int
    var started: Date?
    var updated: Date
    var branch: String?
    var cost: Double?
    var fromApp: Bool           // started from the Claude desktop app rather than the CLI
    var size: Int

    var displayFolder: String {
        if folder == NSHomeDirectory() { return "~ (home)" }
        if folder.contains("/Library/Application Support/Claude/") { return "Claude app workspace" }
        return folder.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// Shell command that resumes this chat.
    var resumeCommand: String { "cd \(ChatLauncher.quote(folder)) && claude --resume \(id)" }

    /// True when the chat was started in (or under) this project folder.
    func belongs(to path: String) -> Bool { folder == path || folder.hasPrefix(path + "/") }
}

/// One message in the read-only preview.
struct ChatLine: Identifiable, Sendable {
    let id: Int
    let user: Bool
    let text: String
}

@MainActor final class ChatStore: ObservableObject {
    static let shared = ChatStore()

    @Published private(set) var chats: [ClaudeChat] = []
    @Published private(set) var loading = false
    /// Set from a project's details to jump to its chats; the main view switches to the chats page.
    @Published var focusFolder: String?

    private var cache: [String: Cached] = [:]
    private struct Cached: Codable, Sendable { let size: Int; let mtime: Date; let chat: ClaudeChat? }

    nonisolated static var root: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects") }
    nonisolated private static var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Atlas/chats-v3.json")   // bump the name when the cached fields change
    }

    private init() {
        // Drop the index from an older format.
        for old in ["chats.json", "chats-v2.json"] {
            try? FileManager.default.removeItem(at: Self.cacheURL.deletingLastPathComponent().appendingPathComponent(old))
        }
        if let data = try? Data(contentsOf: Self.cacheURL),
           let saved = try? JSONDecoder().decode([String: Cached].self, from: data) {
            cache = saved
            chats = saved.values.compactMap(\.chat).sorted { $0.updated > $1.updated }
        }
        reload()
    }

    func count(for path: String) -> Int { chats.filter { $0.belongs(to: path) }.count }

    /// Re-reads transcripts that changed since last time (by size and date) and drops deleted ones.
    func reload() {
        guard !loading else { return }
        loading = true
        let old = cache
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            var fresh: [String: Cached] = [:]
            let folders = (try? fm.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
            for dir in folders {
                let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
                for f in files where f.pathExtension == "jsonl" {
                    let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    let size = v?.fileSize ?? 0, mtime = v?.contentModificationDate ?? .distantPast
                    if let hit = old[f.path], hit.size == size, hit.mtime == mtime {
                        fresh[f.path] = hit
                    } else {
                        fresh[f.path] = Cached(size: size, mtime: mtime, chat: ChatParser.summary(of: f, size: size, mtime: mtime))
                    }
                }
            }
            let list = fresh.values.compactMap(\.chat).sorted { $0.updated > $1.updated }
            let done = fresh
            await MainActor.run {
                self.cache = done
                self.chats = list
                self.loading = false
                self.save()
            }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        let url = Self.cacheURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

enum ChatParser {
    /// Walks the lines of a memory-mapped file.
    private static func lines(_ data: Data, _ body: (UnsafeBufferPointer<UInt8>) -> Bool) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            let n = raw.count
            var start = 0
            while start < n {
                let rest = n - start
                let end: Int
                if let p = memchr(base + start, 0x0A, rest) { end = base.distance(to: UnsafeRawPointer(p)) } else { end = n }
                let line = UnsafeBufferPointer(start: (base + start).assumingMemoryBound(to: UInt8.self), count: end - start)
                if !body(line) { return }
                start = end + 1
            }
        }
    }

    private static func contains(_ line: UnsafeBufferPointer<UInt8>, _ needle: [UInt8]) -> Bool {
        guard line.count >= needle.count, let base = line.baseAddress else { return false }
        return needle.withUnsafeBufferPointer { nb in memmem(base, line.count, nb.baseAddress, nb.count) != nil }
    }

    private static func json(_ line: UnsafeBufferPointer<UInt8>) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(buffer: line)) as? [String: Any]
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    private static let kAiTitle = Array(#""type":"ai-title""#.utf8)
    private static let kCustomTitle = Array(#""type":"custom-title""#.utf8)
    private static let kToolResult = Array(#""tool_result""#.utf8)
    private static let kCost = Array(#""type":"cost-state""#.utf8)
    private static let kUser = Array(#""type":"user""#.utf8)
    private static let kCwd = Array(#""cwd":"#.utf8)

    /// Prompt text from a user record, or nil for tool results, commands and system notes.
    static func promptText(_ o: [String: Any]) -> String? {
        guard o["isMeta"] as? Bool != true, o["isSidechain"] as? Bool != true,
              let m = o["message"] as? [String: Any] else { return nil }
        var text: String?
        if let s = m["content"] as? String { text = s }
        else if let blocks = m["content"] as? [[String: Any]] {
            if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { return nil }
            text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        }
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
              !t.hasPrefix("<"), !t.hasPrefix("Caveat:") else { return nil }
        return t
    }

    static func summary(of url: URL, size: Int, mtime: Date) -> ClaudeChat? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        var aiTitle: String?, customTitle: String?, firstPrompt: String?
        var cwd: String?, branch: String?, entry: String?, started: Date?, cost: Double?
        var prompts = 0

        lines(data) { line in
            let small = line.count < 16_384
            if small {
                if contains(line, kAiTitle), let o = json(line) { aiTitle = o["aiTitle"] as? String ?? aiTitle; return true }
                if contains(line, kCustomTitle), let o = json(line) { customTitle = o["customTitle"] as? String ?? customTitle; return true }
                if contains(line, kCost), let o = json(line) { cost = o["totalCostUSD"] as? Double ?? cost; return true }
            }
            // A prompt is a user record that isn't a tool result (those are most user records).
            if contains(line, kUser), !contains(line, kToolResult), let o = json(line), o["type"] as? String == "user",
               let p = promptText(o) {
                prompts += 1
                if firstPrompt == nil { firstPrompt = p }
            }
            // Folder, branch and start time come from the first records that carry them.
            if cwd == nil || firstPrompt == nil, contains(line, kCwd), let o = json(line) {
                if cwd == nil {
                    cwd = o["cwd"] as? String
                    branch = o["gitBranch"] as? String
                    entry = o["entrypoint"] as? String
                    started = (o["timestamp"] as? String).flatMap { iso.date(from: $0) }
                }
            }
            return true
        }

        guard let folder = cwd, prompts > 0 else { return nil }   // empty sessions
        let title = customTitle ?? aiTitle ?? firstPrompt.map { oneLine($0, 90) } ?? "Untitled chat"
        return ClaudeChat(id: url.deletingPathExtension().lastPathComponent, file: url.path, folder: folder,
                          title: title, prompts: prompts, started: started,
                          updated: mtime, branch: (branch?.isEmpty == false && branch != "HEAD") ? branch : nil, cost: cost,
                          fromApp: entry == "claude-desktop", size: size)
    }

    /// The conversation for the preview: prompts and replies as text, tool calls as one-liners.
    static func conversation(of path: String, limit: Int = 150) -> [ChatLine] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return [] }
        var out: [ChatLine] = []
        let kAssistant = Array(#""type":"assistant""#.utf8)
        lines(data) { line in
            let isUser = contains(line, kUser), isAssistant = !isUser && contains(line, kAssistant)
            guard isUser || isAssistant, let o = json(line), o["isSidechain"] as? Bool != true else { return true }
            if isUser {
                if let t = promptText(o), o["type"] as? String == "user" { out.append(ChatLine(id: out.count, user: true, text: oneLine(t, 1500, keepBreaks: true))) }
            } else if o["type"] as? String == "assistant", let m = o["message"] as? [String: Any], let blocks = m["content"] as? [[String: Any]] {
                for b in blocks {
                    switch b["type"] as? String {
                    case "text":
                        if let t = b["text"] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            out.append(ChatLine(id: out.count, user: false, text: oneLine(t, 1500, keepBreaks: true)))
                        }
                    case "tool_use":
                        if let name = b["name"] as? String { out.append(ChatLine(id: out.count, user: false, text: "⚙︎ \(name)")) }
                    default: break
                    }
                }
            }
            return true
        }
        // Fold runs of tool calls into one line so the preview reads like a conversation.
        var folded: [ChatLine] = []
        for l in out {
            if l.text.hasPrefix("⚙︎ "), let last = folded.last, last.text.hasPrefix("⚙︎ ") {
                let names = last.text.dropFirst(2).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                let name = String(l.text.dropFirst(2))
                let merged = names.contains(name) ? names : names + [name]
                folded[folded.count - 1] = ChatLine(id: last.id, user: false, text: "⚙︎ " + merged.prefix(6).joined(separator: ", "))
            } else {
                folded.append(l)
            }
        }
        return Array(folded.suffix(limit))
    }

    static func oneLine(_ s: String, _ max: Int, keepBreaks: Bool = false) -> String {
        var t = keepBreaks ? s : s.replacingOccurrences(of: "\n", with: " ")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }
}

// MARK: - Resume

enum ChatTerminal: String, CaseIterable, Identifiable {
    case terminal = "Terminal", ghostty = "Ghostty"
    var id: String { rawValue }
    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: self == .terminal ? "com.apple.Terminal" : "com.mitchellh.ghostty") }
    static var installed: [ChatTerminal] { allCases.filter { $0.appURL != nil } }
    static let key = "chatTerminal"
    static var preferred: ChatTerminal {
        let saved = ChatTerminal(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .terminal
        return saved.appURL != nil ? saved : .terminal
    }
}

enum ChatLauncher {
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static var claudePath: String {
        let home = NSHomeDirectory()
        for p in ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            where FileManager.default.isExecutableFile(atPath: p) { return p }
        return "claude"
    }

    /// Opens a terminal in the chat's folder running `claude --resume <id>`. Returns an error message on failure.
    @MainActor static func resume(_ chat: ClaudeChat, in term: ChatTerminal = .preferred) -> String? {
        // Session ids are UUIDs; refuse anything else so nothing odd reaches a shell.
        guard chat.id.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return "Unexpected session id" }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: chat.folder, isDirectory: &isDir), isDir.boolValue else {
            return "Folder no longer exists: \(chat.displayFolder)"
        }
        switch term {
        case .terminal:
            // A .command file opened with Terminal runs in a new window; no Automation permission needed.
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-resume", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let script = dir.appendingPathComponent("\(chat.id).command")
            let body = "#!/bin/zsh -l\ncd -- \(quote(chat.folder)) || exit 1\nclear\nexec \(quote(claudePath)) --resume \(chat.id)\n"
            do {
                try body.write(to: script, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            } catch { return "Couldn't prepare the Terminal script" }
            guard let app = term.appURL else { return "Terminal not found" }
            NSWorkspace.shared.open([script], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        case .ghostty:
            guard let app = term.appURL else { return "Ghostty not found" }
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.arguments = ["--working-directory=\(chat.folder)", "-e", "/bin/zsh", "-lc", "exec \(quote(claudePath)) --resume \(chat.id)"]
            NSWorkspace.shared.openApplication(at: app, configuration: config)
        }
        return nil
    }
}

// MARK: - Views

/// The chats page: search, a filter for one project, and chats grouped by folder.
struct ChatsPage: View {
    @EnvironmentObject var store: ProjectStore
    @ObservedObject var chats = ChatStore.shared
    let search: String
    @Binding var selection: String?
    @AppStorage(ChatTerminal.key) private var termRaw = ChatTerminal.terminal.rawValue
    /// Selected folder tab (display name); nil = all folders.
    @State private var tab: String?

    private var visible: [ClaudeChat] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return chats.chats.filter { c in
            (chats.focusFolder.map { c.belongs(to: $0) } ?? true) &&
            (q.isEmpty || c.title.lowercased().contains(q) || c.displayFolder.lowercased().contains(q)
                || (c.branch?.lowercased().contains(q) ?? false) || c.id.hasPrefix(q))
        }
    }

    /// Folder tabs in order of most recent activity, with counts for the current search.
    private var tabs: [(folder: String, count: Int)] {
        var order: [String] = []
        var count: [String: Int] = [:]
        for c in visible {
            if count[c.displayFolder] == nil { order.append(c.displayFolder) }
            count[c.displayFolder, default: 0] += 1
        }
        return order.map { ($0, count[$0]!) }
    }

    private var shown: [ClaudeChat] {
        guard let tab else { return visible }
        return visible.filter { $0.displayFolder == tab }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Neo.caps("CLAUDE CHATS")).font(Neo.display(Neo.isM3 ? 40 : 22))
                Text("\(visible.count)").font(Neo.mono(14, .bold))
                    .padding(.horizontal, 6).brutal(Neo.yellow, shadow: 2, border: 2)
                Spacer()
                if ChatTerminal.installed.count > 1 {
                    Menu {
                        Picker("Resume in", selection: $termRaw) {
                            ForEach(ChatTerminal.installed) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Text("Resume in \(ChatTerminal.preferred.rawValue)").font(Neo.mono(11, .bold))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help("Which terminal opens resumed chats")
                }
                Button { chats.reload() } label: {
                    HStack(spacing: 6) {
                        if chats.loading { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                        Text(Neo.caps("RELOAD"))
                    }
                }
                .buttonStyle(NeoButtonStyle(fill: Neo.card, shadow: 3, font: Neo.display(13), hPad: 10, vPad: 6))
                .fixedSize()
            }

            if let f = chats.focusFolder {
                HStack(spacing: 8) {
                    Text("Only chats in \(f.replacingOccurrences(of: NSHomeDirectory(), with: "~"))").font(Neo.mono(12, .bold))
                    Button { chats.focusFolder = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)) }
                        .buttonStyle(.plain).accessibilityLabel("Show all chats")
                }
                .padding(.horizontal, 10).padding(.vertical, 6).brutal(Neo.blue, shadow: 2, border: 2)
            }

            if chats.chats.isEmpty && chats.loading {
                EmptyBox(title: "READING CHATS…", text: "Looking through ~/.claude/projects.", fill: Neo.yellow)
            } else if visible.isEmpty {
                EmptyBox(title: "NO CHATS", text: search.isEmpty ? "No Claude Code chats found on this Mac." : "Nothing matches “\(search)”.", fill: Neo.pink)
            } else {
                folderTabs
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(shown) { c in
                        ChatRow(chat: c, selected: selection == c.id, showFolder: tab == nil)
                            .onTapGesture(count: 2) { resume(c) }
                            .simultaneousGesture(TapGesture().onEnded { selection = c.id })
                    }
                }
            }
        }
        .onChange(of: chats.focusFolder) { _, _ in tab = nil }
        .onChange(of: tabs.map(\.folder)) { _, folders in
            if let t = tab, !folders.contains(t) { tab = nil }   // search hid the open tab
        }
    }

    /// One tab per folder, plus All. Material uses a connected button group; other themes use chips.
    @ViewBuilder private var folderTabs: some View {
        let items: [String?] = [nil] + tabs.map { Optional($0.folder) }
        let n: (String?) -> Int = { f in f.map { name in tabs.first { $0.folder == name }?.count ?? 0 } ?? visible.count }
        let name: (String?) -> String = { f in
            guard let f else { return "All" }
            return f == "~ (home)" ? "Home" : (f as NSString).lastPathComponent
        }
        if Neo.isM3 {
            ConnectedGroup(items: items, selected: tab, title: { "\(name($0))  \(n($0))" },
                           symbol: { $0 == nil ? "tray.full" : ($0 == "Claude app workspace" ? "app.badge" : "folder") },
                           pick: { tab = $0 })
        } else {
            FlowLayout(spacing: 10) {
                ForEach(items, id: \.self) { f in
                    let on = tab == f
                    Button { withAnimation(.snappy) { tab = f } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: f == nil ? "tray.full" : "folder").font(.system(size: 11, weight: .bold))
                            Text(Neo.isApple ? "\(name(f))  \(n(f))" : "\(name(f).uppercased()) \(n(f))")
                        }
                    }
                    .buttonStyle(NeoButtonStyle(fill: on ? Neo.ink : Neo.card, fg: on ? Neo.onInk : Neo.ink,
                                                shadow: on ? 0 : 3, font: Neo.display(14), hPad: 12, vPad: 6))
                    .offset(x: on && Neo.isBrutal ? 3 : 0, y: on && Neo.isBrutal ? 3 : 0)
                    .help(f ?? "All folders")
                }
            }
        }
    }

    private func resume(_ c: ClaudeChat) {
        if let err = ChatLauncher.resume(c) { store.flash(err, ok: false) } else { store.flash("RESUMING IN \(ChatTerminal.preferred.rawValue.uppercased())") }
    }
}

struct ChatRow: View {
    @EnvironmentObject var store: ProjectStore
    let chat: ClaudeChat
    let selected: Bool
    var showFolder = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: chat.fromApp ? "app.badge" : "terminal")
                .font(.system(size: 14, weight: .bold))
                .frame(width: 34, height: 34)
                .background(Neo.isM3 ? AnyShapeStyle(Neo.violet) : AnyShapeStyle(Neo.violet), in: Neo.isM3 ? AnyShape(M3Blob(lobes: 9, lobes2: 9, depth: 0.09)) : AnyShape(Neo.shape(0.4)))
            VStack(alignment: .leading, spacing: 4) {
                Text(chat.title).font(Neo.display(15, .semibold)).lineLimit(1)
                HStack(spacing: 10) {
                    Label(shortAgo(chat.updated), systemImage: "clock").lineLimit(1)
                    Label("\(chat.prompts)", systemImage: "text.bubble").help("\(chat.prompts) prompts")
                    if let b = chat.branch { Label(b, systemImage: "arrow.triangle.branch").lineLimit(1) }
                    if let cost = chat.cost, cost > 0 { Text(String(format: "$%.2f", cost)).help("API cost recorded in the chat") }
                    if chat.fromApp { Text("Claude app") }
                    if showFolder && !chat.fromApp { Label(chat.displayFolder, systemImage: "folder").lineLimit(1).truncationMode(.middle) }
                }
                .font(Neo.mono(10.5, .bold)).opacity(0.7)
            }
            Spacer(minLength: 8)
            Button {
                if let err = ChatLauncher.resume(chat) { store.flash(err, ok: false) }
                else { store.flash("RESUMING IN \(ChatTerminal.preferred.rawValue.uppercased())") }
            } label: { Text(Neo.isApple || Neo.isM3 ? "Resume" : "RESUME →") }
                .buttonStyle(NeoButtonStyle(fill: Neo.ink, fg: Neo.onInk, shadow: 2.5, shadowColor: Neo.violet, font: Neo.display(13), hPad: 10, vPad: 5))
                .help("Open \(ChatTerminal.preferred.rawValue) in \(chat.displayFolder) and run claude --resume")
                .fixedSize()
        }
        .padding(12)
        .brutal(Neo.card, shadow: selected ? 6 : 4, shadowColor: selected ? Neo.pink : Neo.ink, border: selected ? 3.5 : 2.5)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Resume") { _ = ChatLauncher.resume(chat) }
            ForEach(ChatTerminal.installed) { t in
                Button("Resume in \(t.rawValue)") { _ = ChatLauncher.resume(chat, in: t) }
            }
            Divider()
            Button("Copy Resume Command") { Actions.copy(chat.resumeCommand); store.flash("RESUME COMMAND COPIED") }
            Button("Copy Session ID") { Actions.copy(chat.id) }
            Button("Show Transcript in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: chat.file)]) }
        }
    }
}

/// Details pane for a chat: facts, actions, and a read-only preview of the conversation.
struct ChatDetail: View {
    @EnvironmentObject var store: ProjectStore
    let chat: ClaudeChat
    @State private var lines: [ChatLine]?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(chat.title).font(Neo.display(Neo.isM3 ? 26 : 20)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                Row("Folder", chat.displayFolder)
                if let s = chat.started { Row("Started", s.formatted(date: .abbreviated, time: .shortened)) }
                Row("Last active", chat.updated.formatted(date: .abbreviated, time: .shortened))
                Row("Prompts", "\(chat.prompts)")
                if let b = chat.branch { Row("Branch", b) }
                if let c = chat.cost, c > 0 { Row("Cost", String(format: "$%.2f", c)) }
                Row("Session", chat.id)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .brutal(Neo.card, shadow: 4, border: 2.5)

            VStack(spacing: 10) {
                action("Resume in \(ChatTerminal.preferred.rawValue)", "play.fill", Neo.ink, Neo.onInk) {
                    if let err = ChatLauncher.resume(chat) { store.flash(err, ok: false) }
                    else { store.flash("RESUMING IN \(ChatTerminal.preferred.rawValue.uppercased())") }
                }
                action("Copy resume command", "doc.on.doc") { Actions.copy(chat.resumeCommand); store.flash("RESUME COMMAND COPIED") }
                action("Show transcript in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: chat.file)]) }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(Neo.caps("CONVERSATION")).font(Neo.mono(10.5, .bold)).tracking(Neo.track(1.2)).opacity(0.7)
                if let lines {
                    if lines.isEmpty { Text("Nothing to show.").font(Neo.mono(12)) }
                    if lines.count >= 150 { Text("Showing the latest 150 messages.").font(Neo.mono(10.5)).opacity(0.6) }
                    ForEach(lines) { l in bubble(l) }
                } else {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Loading…").font(Neo.mono(12)) }
                }
            }
        }
        .padding(18).padding(.top, 30)
        .task(id: chat.id) {
            lines = nil
            let path = chat.file
            let result = await Task.detached(priority: .userInitiated) { ChatParser.conversation(of: path) }.value
            lines = result
        }
    }

    @ViewBuilder private func bubble(_ l: ChatLine) -> some View {
        let tool = l.text.hasPrefix("⚙︎ ")
        HStack {
            if l.user { Spacer(minLength: 30) }
            Text(l.text)
                .font(tool ? Neo.mono(10.5) : Neo.display(12.5, .regular))
                .opacity(tool ? 0.6 : 1)
                .textSelection(.enabled)
                .padding(.horizontal, tool ? 0 : 11).padding(.vertical, tool ? 0 : 8)
                .background {
                    if !tool {
                        RoundedRectangle(cornerRadius: Neo.isBrutal ? 0 : 14, style: .continuous)
                            .fill(l.user ? Neo.yellow : Neo.card)
                    }
                }
                .overlay {
                    if !tool && Neo.isBrutal { Rectangle().strokeBorder(Neo.ink, lineWidth: 2) }
                }
                .frame(maxWidth: .infinity, alignment: l.user ? .trailing : .leading)
            if !l.user { Spacer(minLength: 30) }
        }
    }

    private func action(_ title: String, _ symbol: String, _ fill: Color = Neo.card, _ fg: Color = Neo.ink, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12, weight: .heavy)).frame(width: 16)
                Text(title)
                Spacer()
            }
        }
        .buttonStyle(NeoButtonStyle(fill: fill, fg: fg, shadow: 3.5, font: Neo.display(14), hPad: 12, vPad: 8, fullWidth: true))
    }
}
