import Foundation

/// Walks folders looking for project roots, works out each project's type, and stops
/// descending once a project is found (so nested manifests/backups aren't double counted).
struct Scanner {
    private let fm = FileManager.default
    private let home = URL(fileURLWithPath: NSHomeDirectory())
    var maxDepth = 4

    /// Folders that are never projects themselves and are expensive to walk.
    static let skipNames: Set<String> = [
        "Library", "Applications", "Pictures", "Music", "Movies", "Public", "Postman",
        "node_modules", "Pods", "DerivedData", "build", "dist", "out", "venv", "env",
        "force-app", "screenshots", "recordings", "Screen Studio Projects", "Zoom",
        "Screen Studio Presets", "Screen Studio Background Audio",
    ]

    func scan(roots: [URL]) -> [Project] {
        let orgs = OrgDirectory()
        var found: [Project] = []
        var seen = Set<String>()
        for root in roots {
            walk(root, depth: 0, isRoot: true, orgs: orgs, into: &found, seen: &seen)
        }
        // Disambiguate generic names like "Salesforce" that appear in several folders.
        let counts = Dictionary(grouping: found, by: \.name).mapValues(\.count)
        for i in found.indices where counts[found[i].name, default: 0] > 1 {
            let parent = found[i].url.deletingLastPathComponent().lastPathComponent
            found[i].name = "\(parent) / \(found[i].name)"
        }
        return found
    }

    private func walk(_ dir: URL, depth: Int, isRoot: Bool, orgs: OrgDirectory,
                      into found: inout [Project], seen: inout Set<String>) {
        guard !seen.contains(dir.path) else { return }
        seen.insert(dir.path)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        let nameSet = Set(names)

        // Home itself is never a project, even if it has a stray package.json.
        if !(isRoot && dir.path == home.path), var project = detect(dir, names: nameSet) {
            enrich(&project, orgs: orgs)
            found.append(project)
            return
        }
        guard depth < maxDepth else { return }
        for name in names.sorted() where !name.hasPrefix(".") && !Self.skipNames.contains(name) {
            let child = dir.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue,
                  !["app", "xcodeproj", "xcworkspace", "bundle", "framework", "photoslibrary"]
                    .contains(child.pathExtension) else { continue }
            walk(child, depth: depth + 1, isRoot: false, orgs: orgs, into: &found, seen: &seen)
        }
    }

    // MARK: - Detection

    private func detect(_ dir: URL, names: Set<String>) -> Project? {
        func has(_ n: String) -> Bool { names.contains(n) }
        func read(_ n: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8)) ?? "" }
        let name = dir.lastPathComponent

        if has("sfdx-project.json") { return Project(url: dir, name: name, kind: .sfdx) }

        if has("Package.swift") {
            let build = read("build.sh")
            let pkg = read("Package.swift")
            let isApp = build.contains(".app") || has("Info.plist")
                || (pkg.contains(".macOS") && pkg.contains("executableTarget") && appSourceExists(dir))
            var p = Project(url: dir, name: name, kind: isApp ? .macApp : .swiftPackage)
            p.hasBuildScript = has("build.sh")
            if isApp { p.appName = firstMatch(#"([A-Za-z0-9_\-]+)\.app"#, in: build) ?? name }
            return p
        }

        if let proj = names.first(where: { $0.hasSuffix(".xcodeproj") }) {
            let pbx = (try? String(contentsOf: dir.appendingPathComponent(proj).appendingPathComponent("project.pbxproj"), encoding: .utf8)) ?? ""
            let kind: Kind = pbx.contains("SDKROOT = iphoneos") && !pbx.contains("SDKROOT = macosx") ? .xcodeIOS : .xcodeMac
            var p = Project(url: dir, name: name, kind: kind)
            p.appName = (proj as NSString).deletingPathExtension
            return p
        }

        if has("pubspec.yaml") { return Project(url: dir, name: name, kind: .flutter) }

        let gradleFiles = ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"].filter(has)
        if !gradleFiles.isEmpty {
            let text = (gradleFiles.map(read) + [read("app/build.gradle.kts"), read("app/build.gradle")]).joined()
            let android = text.localizedCaseInsensitiveContains("android") || has("gradle.properties") && read("gradle.properties").contains("android")
            var p = Project(url: dir, name: name, kind: android ? .android : .gradle)
            if text.contains("wear") || text.contains("watchface") { p.tags.append("Wear OS") }
            if gradleFiles.contains(where: { $0.hasSuffix(".kts") }) { p.tags.append("Kotlin DSL") }
            return p
        }

        if has("package.json") {
            let deps = packageDeps(dir.appendingPathComponent("package.json"))
            let kind: Kind =
                deps.contains("react-native") || deps.contains("expo") ? .reactNative :
                deps.contains("next") ? .next :
                deps.contains("electron") ? .electron :
                deps.contains("react") ? .react :
                deps.contains("vite") ? .vite : .node
            var p = Project(url: dir, name: name, kind: kind)
            if has("tsconfig.json") { p.tags.append("TypeScript") }
            if deps.contains("@remix-run/react") || deps.contains("@remix-run/node") { p.tags.append("Remix") }
            if deps.contains("tailwindcss") { p.tags.append("Tailwind") }
            if kind != .vite && deps.contains("vite") { p.tags.append("Vite") }
            return p
        }

        if has("pyproject.toml") || has("requirements.txt") || has("setup.py") || has("Pipfile") {
            var p = Project(url: dir, name: name, kind: .python)
            let reqs = read("requirements.txt") + read("pyproject.toml")
            for (dep, tag) in [("django", "Django"), ("flask", "Flask"), ("fastapi", "FastAPI"),
                               ("pandas", "pandas"), ("torch", "PyTorch"), ("matplotlib", "matplotlib"), ("fastf1", "FastF1")]
                where reqs.localizedCaseInsensitiveContains(dep) { p.tags.append(tag) }
            return p
        }
        if has("go.mod") { return Project(url: dir, name: name, kind: .go) }
        if has("Cargo.toml") { return Project(url: dir, name: name, kind: .rust) }

        // Plain metadata folders (retrieved with a package.xml but no sfdx-project.json)
        if has("package.xml") || fm.fileExists(atPath: dir.appendingPathComponent("manifest/package.xml").path) {
            return Project(url: dir, name: name, kind: .sfManifest)
        }
        if fm.fileExists(atPath: dir.appendingPathComponent(".git").path) {
            return Project(url: dir, name: name, kind: .git)
        }
        return nil
    }

    private func appSourceExists(_ dir: URL) -> Bool {
        guard let e = fm.enumerator(at: dir.appendingPathComponent("Sources"), includingPropertiesForKeys: nil) else { return false }
        for case let url as URL in e where url.pathExtension == "swift" {
            let s = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            if s.contains(": App {") || s.contains("NSApplication") { return true }
        }
        return false
    }

    private func packageDeps(_ url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var out = Set<String>()
        for key in ["dependencies", "devDependencies"] {
            if let d = json[key] as? [String: Any] { out.formUnion(d.keys) }
        }
        return out
    }

    // MARK: - Details

    private func enrich(_ p: inout Project, orgs: OrgDirectory) {
        p.branch = gitBranch(p.url)
        var latest = modDate(p.url)

        switch p.kind {
        case .sfdx, .sfManifest:
            let (stats, newest) = salesforceStats(p.url)
            p.stats = stats
            latest = max(latest ?? .distantPast, newest ?? .distantPast)
            if let json = jsonObject(p.url.appendingPathComponent("sfdx-project.json")) {
                p.apiVersion = json["sourceApiVersion"] as? String
                if let ns = json["namespace"] as? String, !ns.isEmpty { p.tags.append("ns: \(ns)") }
            }
            if let alias = targetOrg(p.url) { p.org = orgs.lookup(alias) }
            if p.kind == .sfManifest && p.apiVersion == nil {
                let xml = (try? String(contentsOf: p.url.appendingPathComponent("manifest/package.xml"), encoding: .utf8))
                    ?? (try? String(contentsOf: p.url.appendingPathComponent("package.xml"), encoding: .utf8)) ?? ""
                p.apiVersion = firstMatch(#"<version>([\d.]+)</version>"#, in: xml)
            }
        case .macApp, .xcodeMac:
            if let app = p.appName {
                for base in ["/Applications", NSHomeDirectory() + "/Applications"] {
                    let url = URL(fileURLWithPath: "\(base)/\(app).app")
                    if fm.fileExists(atPath: url.path) { p.installedApp = url; break }
                }
            }
            p.tags.append("Swift")
            latest = max(latest ?? .distantPast, newestFile(in: p.url.appendingPathComponent("Sources")) ?? .distantPast)
        default:
            latest = max(latest ?? .distantPast, newestFile(in: p.url, limit: 4000) ?? .distantPast)
        }
        p.modified = latest
    }

    private func targetOrg(_ dir: URL) -> String? {
        if let j = jsonObject(dir.appendingPathComponent(".sf/config.json")), let a = j["target-org"] as? String { return a }
        if let j = jsonObject(dir.appendingPathComponent(".sfdx/sfdx-config.json")), let a = j["defaultusername"] as? String { return a }
        return nil
    }

    private func salesforceStats(_ dir: URL) -> (SFStats, Date?) {
        var s = SFStats()
        var newest: Date?
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return (s, nil) }
        for case let url as URL in e {
            let name = url.lastPathComponent
            if name == "node_modules" || name == "backups" { e.skipDescendants(); continue }
            let v = try? url.resourceValues(forKeys: Set(keys))
            let parent = url.deletingLastPathComponent().lastPathComponent
            if v?.isDirectory == true {
                switch parent {
                case "lwc" where name != "jsconfig.json": s.lwc += 1; e.skipDescendants()
                case "aura": s.aura += 1; e.skipDescendants()
                case "objects": s.objects += 1; e.skipDescendants()
                default: break
                }
                continue
            }
            if let d = v?.contentModificationDate, d > (newest ?? .distantPast) { newest = d }
            if name.hasSuffix(".cls") { s.classes += 1 }
            else if name.hasSuffix(".trigger") { s.triggers += 1 }
            else if name.hasSuffix(".flow-meta.xml") || name.hasSuffix(".flow") { s.flows += 1 }
        }
        return (s, newest)
    }

    private func newestFile(in dir: URL, limit: Int = 2000) -> Date? {
        let skip: Set<String> = ["node_modules", ".git", ".build", "build", "dist", ".gradle", "venv", ".venv", "__pycache__", ".next"]
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return nil }
        var newest: Date?, n = 0
        for case let url as URL in e {
            if skip.contains(url.lastPathComponent) { e.skipDescendants(); continue }
            n += 1; if n > limit { break }
            if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               d > (newest ?? .distantPast) { newest = d }
        }
        return newest
    }

    private func gitBranch(_ dir: URL) -> String? {
        guard let head = try? String(contentsOf: dir.appendingPathComponent(".git/HEAD"), encoding: .utf8) else { return nil }
        let t = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("ref: refs/heads/") { return String(t.dropFirst("ref: refs/heads/".count)) }
        return String(t.prefix(7)) // detached HEAD
    }

    private func modDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}

/// Maps sf CLI aliases to org details using ~/.sfdx/alias.json and the per-user auth files.
/// Only non-secret fields are read.
struct OrgDirectory {
    private var aliases: [String: String] = [:]
    private let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".sfdx")

    init() {
        if let j = jsonObject(dir.appendingPathComponent("alias.json")), let orgs = j["orgs"] as? [String: String] {
            aliases = orgs
        }
    }

    func lookup(_ aliasOrUser: String) -> OrgInfo {
        let username = aliases[aliasOrUser] ?? (aliasOrUser.contains("@") ? aliasOrUser : nil)
        var info = OrgInfo(alias: aliasOrUser, username: username)
        if let username, let j = jsonObject(dir.appendingPathComponent("\(username).json")) {
            info.isSandbox = j["isSandbox"] as? Bool
            info.isScratch = (j["isScratch"] as? Bool) ?? false
            info.instanceURL = j["instanceUrl"] as? String
            info.edition = j["orgEdition"] as? String
        }
        return info
    }
}

func jsonObject(_ url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

func firstMatch(_ pattern: String, in text: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
    return String(text[r])
}
