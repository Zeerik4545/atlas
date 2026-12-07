import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var category: Category? = .all
    @State private var search = ""
    @State private var sort: SortOrder = .recent
    @State private var selection: Project.ID?
    @State private var showInspector = true

    private var visible: [Project] {
        let cat = category ?? .all
        var list = store.projects.filter { store.matches($0, cat) }
        if !search.isEmpty {
            list = list.filter { p in
                [p.name, p.kind.label, p.displayPath, p.org?.alias ?? "", p.org?.username ?? "", p.branch ?? ""]
                    .contains { $0.localizedCaseInsensitiveContains(search) }
                || p.tags.contains { $0.localizedCaseInsensitiveContains(search) }
            }
        }
        switch sort {
        case .recent: list.sort { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        case .name: list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .type: list.sort { ($0.kind.label, $0.name) < ($1.kind.label, $1.name) }
        }
        // Pinned float to the top
        return list.filter { store.pinned.contains($0.id) } + list.filter { !store.pinned.contains($0.id) }
    }

    private var selected: Project? { store.projects.first { $0.id == selection } }

    var body: some View {
        NavigationSplitView {
            Sidebar(category: $category)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            Group {
                if store.projects.isEmpty && store.scanning {
                    ProgressView("Scanning your Mac for projects…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visible.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "No projects here" : "No matches",
                                           systemImage: search.isEmpty ? "folder" : "magnifyingglass",
                                           description: Text(search.isEmpty ? "Try another category or add a folder to scan." : "Nothing matches “\(search)”."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 14)], spacing: 14) {
                            ForEach(visible) { p in
                                ProjectCard(project: p, selected: p.id == selection, pinned: store.pinned.contains(p.id))
                                    .onTapGesture(count: 2) { Actions.open(p, in: .preferred(for: p.kind)) }
                                    .simultaneousGesture(TapGesture().onEnded { selection = p.id; showInspector = true })
                                    .contextMenu { ProjectMenu(project: p) }
                            }
                        }
                        .padding(18)
                    }
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
            .navigationTitle(category?.rawValue ?? "Projects")
            .navigationSubtitle(subtitle)
            .searchable(text: $search, placement: .toolbar, prompt: "Search name, org, branch, type…")
            .toolbar {
                ToolbarItemGroup {
                    Picker("Sort", selection: $sort) {
                        ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 150)
                    Button { store.scan() } label: {
                        if store.scanning { ProgressView().controlSize(.small) } else { Label("Rescan", systemImage: "arrow.clockwise") }
                    }
                    .help("Rescan (⌘R)")
                    Button { showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.right") }
                }
            }
            .inspector(isPresented: $showInspector) {
                Group {
                    if let p = selected { ProjectDetail(project: p) }
                    else { ContentUnavailableView("Select a project", systemImage: "cursorarrow.click.2",
                                                  description: Text("Double-click a card to open it in its editor.")) }
                }
                .inspectorColumnWidth(min: 300, ideal: 330, max: 420)
            }
        }
    }

    private var subtitle: String {
        let n = visible.count
        return "\(n) project\(n == 1 ? "" : "s")"
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var category: Category?

    var body: some View {
        List(selection: $category) {
            Section("Library") {
                ForEach(Category.allCases) { c in
                    let n = store.count(c)
                    if c == .all || n > 0 || c == .pinned {
                        Label(c.rawValue, systemImage: c.symbol)
                            .badge(n)
                            .tag(c)
                    }
                }
            }
            if !orgs.isEmpty {
                Section("Salesforce Orgs") {
                    ForEach(orgs, id: \.alias) { org in
                        HStack(spacing: 6) {
                            Circle().fill(envColor(org)).frame(width: 7, height: 7)
                            Text(org.alias).lineLimit(1)
                            Spacer()
                            if let e = org.envLabel { Text(e).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                        }
                        .help(org.username ?? org.alias)
                    }
                }
            }
            Section("Scanning") {
                ForEach(store.roots, id: \.self) { root in
                    Label(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~").replacingOccurrences(of: "~/", with: ""), systemImage: "folder")
                        .lineLimit(1)
                        .contextMenu { Button("Stop Scanning This Folder") { store.removeRoot(root) } }
                }
                Button { store.addRoot() } label: { Label("Add Folder…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
    }

    private var orgs: [OrgInfo] {
        var seen = Set<String>()
        return store.projects.compactMap(\.org).filter { seen.insert($0.alias).inserted }
            .sorted { ($0.isSandbox == false ? 0 : 1, $0.alias.lowercased()) < ($1.isSandbox == false ? 0 : 1, $1.alias.lowercased()) }
    }
}

func envColor(_ org: OrgInfo) -> Color {
    if org.isScratch { return .purple }
    switch org.isSandbox {
    case .some(false): return .red
    case .some(true): return .green
    case nil: return .gray
    }
}

// MARK: - Card

struct ProjectCard: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    let selected: Bool
    let pinned: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                KindIcon(kind: project.kind, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(.headline).lineLimit(1)
                    Text(project.kind.label).font(.subheadline).foregroundStyle(project.kind.color)
                }
                Spacer(minLength: 0)
                Button { store.togglePin(project) } label: {
                    Image(systemName: pinned ? "star.fill" : "star")
                        .foregroundStyle(pinned ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .help(pinned ? "Unpin" : "Pin to top")
            }

            Text(project.displayPath)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)

            if let org = project.org {
                HStack(spacing: 6) {
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundStyle(envColor(org))
                    if let user = org.username {
                        Text(user).fontWeight(.medium)
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    } else {
                        Text("Not logged in to “\(org.alias)”").foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .help(org.username.map { "Connected as \($0) (alias: \(org.alias))" } ?? "No sf CLI login found for alias \(org.alias)")
            }

            FlowChips(chips: chips)

            Spacer(minLength: 0)
            HStack {
                if let d = project.modified {
                    Text("Edited \(d.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                CardButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Open in \(Editor.preferred(for: project.kind).rawValue)") {
                    Actions.open(project, in: .preferred(for: project.kind))
                }
                CardButton(symbol: "terminal", help: "Open in Terminal") { Actions.terminal(project) }
                CardButton(symbol: "folder", help: "Show in Finder") { Actions.reveal(project) }
                if project.org != nil {
                    CardButton(symbol: "safari", help: "Open org in browser (sf org open)") { Actions.openOrg(project) }
                }
                if project.installedApp != nil {
                    CardButton(symbol: "play.fill", help: "Launch app") { Actions.launch(project) }
                }
            }
        }
        .padding(14)
        .frame(minHeight: 150, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
        .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
        .contentShape(Rectangle())
    }

    private var chips: [Chip] {
        var c: [Chip] = []
        if let org = project.org {
            if let env = org.envLabel { c.append(Chip(text: env, color: envColor(org), strong: org.isSandbox == false)) }
            c.append(Chip(text: org.alias, symbol: "person.crop.circle", color: .secondary))
        }
        if let s = project.stats, s.total > 0 {
            c.append(Chip(text: "\(s.classes) Apex · \(s.lwc) LWC", color: .secondary))
        }
        if let api = project.apiVersion { c.append(Chip(text: "API \(api)", color: .secondary)) }
        if project.installedApp != nil { c.append(Chip(text: "Installed", symbol: "checkmark.circle.fill", color: .green)) }
        if let b = project.branch { c.append(Chip(text: b, symbol: "arrow.triangle.branch", color: .secondary)) }
        c += project.tags.map { Chip(text: $0, color: .secondary) }
        return c
    }
}

struct CardButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.1) : .clear))
        }
        .buttonStyle(.plain)
        .foregroundStyle(hover ? .primary : .secondary)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct KindIcon: View {
    let kind: Kind
    var size: CGFloat = 36
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26)
            .fill(LinearGradient(colors: [kind.color.opacity(0.85), kind.color], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(Image(systemName: kind.symbol).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white))
    }
}

struct Chip: Hashable {
    var text: String
    var symbol: String? = nil
    var color: Color
    var strong = false
    func hash(into h: inout Hasher) { h.combine(text) }
    static func == (a: Chip, b: Chip) -> Bool { a.text == b.text }
}

struct FlowChips: View {
    let chips: [Chip]
    var body: some View {
        FlowLayout(spacing: 5) {
            ForEach(chips, id: \.self) { chip in
                HStack(spacing: 3) {
                    if let s = chip.symbol { Image(systemName: s).font(.system(size: 9)) }
                    Text(chip.text).lineLimit(1)
                }
                .font(.caption.weight(chip.strong ? .bold : .medium))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .foregroundStyle(chip.strong ? Color.white : chip.color == .secondary ? Color.primary.opacity(0.75) : chip.color)
                .background(Capsule().fill(chip.strong ? chip.color : (chip.color == .secondary ? Color.primary.opacity(0.07) : chip.color.opacity(0.14))))
            }
        }
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Context menu

struct ProjectMenu: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    var body: some View {
        ForEach(Editor.options(for: project.kind)) { e in
            Button("Open in \(e.rawValue)") { Actions.open(project, in: e) }
        }
        Divider()
        Button("Open in Terminal") { Actions.terminal(project) }
        Button("Start Claude Code Here") { Actions.claude(project) }
        Button("Show in Finder") { Actions.reveal(project) }
        Button("Copy Path") { Actions.copyPath(project) }
        if project.org != nil {
            Divider()
            Button("Open Org in Browser") { Actions.openOrg(project) }
        }
        if project.hasBuildScript || project.installedApp != nil {
            Divider()
            if project.installedApp != nil { Button("Launch \(project.appName ?? "App")") { Actions.launch(project) } }
            if project.hasBuildScript { Button("Build & Install (./build.sh)") { Actions.buildAndInstall(project) } }
        }
        Divider()
        Button(store.pinned.contains(project.id) ? "Unpin" : "Pin to Top") { store.togglePin(project) }
    }
}

// MARK: - Inspector

struct ProjectDetail: View {
    let project: Project
    var body: some View { ScrollView { DetailContent(project: project) } }
}

struct DetailContent: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project

    var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    KindIcon(kind: project.kind, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name).font(.title3.bold()).lineLimit(2)
                        Text(project.kind.label).foregroundStyle(project.kind.color).font(.subheadline.weight(.medium))
                    }
                }

                if let org = project.org, org.isSandbox == false {
                    Label("Connected to a production org. Double-check before deploying.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.white)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.gradient))
                }

                if let s = project.stats, s.total > 0 {
                    Section2("Metadata") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            Stat(value: s.classes, label: "Apex")
                            Stat(value: s.triggers, label: "Triggers")
                            Stat(value: s.lwc, label: "LWC")
                            Stat(value: s.aura, label: "Aura")
                            Stat(value: s.flows, label: "Flows")
                            Stat(value: s.objects, label: "Objects")
                        }
                    }
                }

                Section2("Details") {
                    VStack(spacing: 8) {
                        Row("Location", project.displayPath)
                        if let b = project.branch { Row("Git branch", b) }
                        if let d = project.modified { Row("Last edited", d.formatted(date: .abbreviated, time: .shortened)) }
                        if let api = project.apiVersion { Row("API version", api) }
                        if !project.tags.isEmpty { Row("Tags", project.tags.joined(separator: ", ")) }
                        if let app = project.installedApp { Row("Installed at", app.path) }
                    }
                }

                if let org = project.org {
                    Section2("Default Org") {
                        VStack(spacing: 8) {
                            Row("Alias", org.alias)
                            if let e = org.envLabel { Row("Environment", e == "PROD" ? "Production" : e) }
                            if let u = org.username { Row("Username", u) }
                            if let i = org.instanceURL { Row("Instance", i.replacingOccurrences(of: "https://", with: "")) }
                            if let ed = org.edition { Row("Edition", ed) }
                        }
                    }
                }

                Section2("Actions") {
                    VStack(spacing: 6) {
                        ForEach(Editor.options(for: project.kind)) { e in
                            ActionButton(title: "Open in \(e.rawValue)", symbol: "chevron.left.forwardslash.chevron.right") { Actions.open(project, in: e) }
                        }
                        if project.org != nil {
                            ActionButton(title: "Open Org in Browser", symbol: "safari") { Actions.openOrg(project) }
                        }
                        if project.installedApp != nil {
                            ActionButton(title: "Launch \(project.appName ?? "App")", symbol: "play.fill") { Actions.launch(project) }
                        }
                        if project.hasBuildScript {
                            ActionButton(title: "Build & Install", symbol: "hammer") { Actions.buildAndInstall(project) }
                        }
                        ActionButton(title: "Start Claude Code Here", symbol: "sparkles") { Actions.claude(project) }
                        ActionButton(title: "Open in Terminal", symbol: "terminal") { Actions.terminal(project) }
                        ActionButton(title: "Show in Finder", symbol: "folder") { Actions.reveal(project) }
                        ActionButton(title: "Copy Path", symbol: "doc.on.doc") { Actions.copyPath(project) }
                    }
                }
            }
            .padding(18)
    }
}

struct Section2<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content
        }
    }
}

struct Row: View {
    let key: String, value: String
    init(_ key: String, _ value: String) { self.key = key; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
    }
}

struct Stat: View {
    let value: Int, label: String
    var body: some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title3.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

struct ActionButton: View {
    let title: String, symbol: String, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(hover ? 0.10 : 0.05)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
