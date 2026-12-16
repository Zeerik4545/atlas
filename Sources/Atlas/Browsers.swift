import AppKit
import SwiftUI

/// Chromium browsers whose profiles Atlas can open an org in.
enum Browser: String, CaseIterable {
    case chrome = "Chrome", brave = "Brave"

    var app: URL {
        switch self {
        case .chrome: URL(fileURLWithPath: "/Applications/Google Chrome.app")
        case .brave: URL(fileURLWithPath: "/Applications/Brave Browser.app")
        }
    }
    /// `Local State` holds the profile list (directory, display name, signed-in email).
    var localState: URL {
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        switch self {
        case .chrome: return support.appendingPathComponent("Google/Chrome/Local State")
        case .brave: return support.appendingPathComponent("BraveSoftware/Brave-Browser/Local State")
        }
    }
    var installed: Bool { FileManager.default.fileExists(atPath: app.path) }
}

struct BrowserProfile: Identifiable, Hashable {
    let browser: Browser
    let dir: String      // "Default", "Profile 1", …
    let name: String     // what Chrome shows in its profile menu
    let email: String?
    var id: String { browser.rawValue + "/" + dir }
}

enum BrowserProfiles {
    /// Reads every installed browser's profiles. `blocked` is true when macOS refused access
    /// (Privacy & Security › App Data), so the picker can say how to fix it.
    static func load() -> (profiles: [BrowserProfile], blocked: Bool) {
        var all: [BrowserProfile] = []
        var blocked = false
        for b in Browser.allCases where b.installed {
            let data: Data
            do { data = try Data(contentsOf: b.localState) } catch {
                if (error as NSError).code == NSFileReadNoPermissionError { blocked = true }
                continue
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let profile = json["profile"] as? [String: Any],
                  let cache = profile["info_cache"] as? [String: [String: Any]] else { continue }
            let order = (profile["profiles_order"] as? [String]) ?? cache.keys.sorted()
            let dirs = order.filter { cache[$0] != nil } + cache.keys.filter { !order.contains($0) }.sorted()
            for dir in dirs {
                let info = cache[dir] ?? [:]
                let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                all.append(BrowserProfile(browser: b, dir: dir, name: info["name"] as? String ?? dir, email: email))
            }
        }
        if !all.isEmpty {
            let rows = all.map { [$0.browser.rawValue, $0.dir, $0.name, $0.email ?? ""] }
            UserDefaults.standard.set(rows, forKey: "browserProfiles")
        } else if blocked, let rows = UserDefaults.standard.array(forKey: "browserProfiles") as? [[String]] {
            all = rows.compactMap { r in
                guard r.count == 4, let b = Browser(rawValue: r[0]) else { return nil }
                return BrowserProfile(browser: b, dir: r[1], name: r[2], email: r[3].isEmpty ? nil : r[3])
            }
        }
        return (all, blocked)
    }

    /// Opens `url` in a specific browser profile (works whether or not the browser is running).
    static func open(_ url: String, in p: BrowserProfile) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-na", p.browser.app.path, "--args", "--profile-directory=\(p.dir)", url]
        try? task.run()
    }
}

// MARK: - Picker

/// Popover listing browser profiles to open an org in. The last one used for the org comes first.
struct OrgOpenPicker: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    let dismiss: () -> Void
    @State var loaded = BrowserProfiles.load()

    private var alias: String { project.org?.alias ?? "" }
    private var profiles: [BrowserProfile] {
        let last = store.lastProfile[alias]
        return loaded.profiles.sorted { a, b in (a.id == last ? 0 : 1) < (b.id == last ? 0 : 1) }
    }
    private let swatches = [Neo.yellow, Neo.pink, Neo.green, Neo.violet, Neo.orange, Neo.teal, Neo.blue]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("OPEN").font(Neo.mono(10.5, .bold)).tracking(1.2).opacity(0.7)
                Text(alias).font(Neo.display(15)).lineLimit(1)
                if let org = project.org, let env = org.envLabel { NeoTag(text: env.uppercased(), fill: envColor(org), fg: org.isSandbox == false ? Neo.onRed : Neo.ink) }
                Spacer(minLength: 0)
                Text("IN…").font(Neo.mono(10.5, .bold)).tracking(1.2).opacity(0.7)
            }

            if loaded.blocked && profiles.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CAN'T READ CHROME PROFILES").font(Neo.mono(10.5, .bold))
                    Text("macOS is blocking Atlas from reading Chrome's profile list. Give Atlas Full Disk Access, then reopen this.")
                        .font(Neo.display(12, .medium)).fixedSize(horizontal: false, vertical: true)
                    Button("OPEN PRIVACY SETTINGS →") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                    .buttonStyle(NeoButtonStyle(fill: Neo.ink, fg: Neo.onInk, shadow: 2.5, font: Neo.display(12), hPad: 8, vPad: 4))
                    .padding(.top, 4)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .brutal(Neo.yellow, shadow: 3, border: 2.5)
            }

            ForEach(profiles) { p in
                Button { go(p) } label: {
                    HStack(spacing: 10) {
                        Text(String(p.name.prefix(1)).uppercased())
                            .font(Neo.display(14)).frame(width: 26, height: 26)
                            .background(swatches[(loaded.profiles.firstIndex(of: p) ?? 0) % swatches.count])
                            .clipShape(Neo.shape(0.3))
                            .overlay(Neo.shape(0.3).strokeBorder(Neo.isBrutal ? Neo.ink : Neo.line, lineWidth: Neo.lineW(2)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(Neo.display(14)).lineLimit(1)
                            if let e = p.email { Text(e).font(Neo.mono(10.5)).opacity(0.75).lineLimit(1).truncationMode(.middle) }
                        }
                        Spacer(minLength: 6)
                        if store.lastProfile[alias] == p.id { NeoTag(text: "LAST", fill: Neo.yellow) }
                        if Set(loaded.profiles.map(\.browser)).count > 1 { NeoTag(text: p.browser.rawValue.uppercased()) }
                    }
                }
                .buttonStyle(NeoButtonStyle(fill: Neo.card, shadow: 3, hPad: 8, vPad: 6, fullWidth: true))
            }

            Button { go(nil) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "safari.fill").font(.system(size: 13, weight: .bold)).frame(width: 26, height: 26)
                    Text("Default browser").font(Neo.display(14))
                    Spacer()
                    if store.lastProfile[alias] == "default" { NeoTag(text: "LAST", fill: Neo.yellow) }
                }
            }
            .buttonStyle(NeoButtonStyle(fill: Neo.paper2, shadow: 3, hPad: 8, vPad: 6, fullWidth: true))
        }
        .padding(14)
        .padding(.trailing, 3).padding(.bottom, 3)
        .frame(width: 330)
        .background(Neo.style == .glass ? Color.clear : Neo.paper)
        .foregroundStyle(Neo.ink)
    }

    private func go(_ p: BrowserProfile?) {
        dismiss()
        store.openOrg(project, in: p)
    }
}
