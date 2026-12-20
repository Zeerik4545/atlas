import SwiftUI

/// What the sidebar (or a stat tile) is filtering by.
enum Scope: Hashable {
    case category(Category)
    case org(String)
    case production
    case chats

    var title: String {
        switch self {
        case .chats: "CLAUDE CHATS"
        case .category(let c): c.rawValue.uppercased()
        case .org(let a): "ORG · \(a.uppercased())"
        case .production: "TOUCHING PROD"
        }
    }
}

/// Layout breakpoints, decided from the window width.
struct LayoutMode {
    let width: CGFloat
    static let sidebarW: CGFloat = 236
    static let inspectorW: CGFloat = 340

    /// Sidebar shows by default when there's room for it plus a usable content area.
    var autoSidebar: Bool { width >= 900 }
    /// Inspector sits beside the content when the content keeps at least ~600pt; otherwise it floats over it.
    func inspectorDocked(sidebar: Bool) -> Bool {
        width - (sidebar ? Self.sidebarW + 3 : 0) - Self.inspectorW - 3 >= 600
    }
}

struct ContentView: View {
    @EnvironmentObject var store: ProjectStore
    // ATLAS_START=chats opens on the chats page (used for screenshots).
    @State private var scope: Scope = ProcessInfo.processInfo.environment["ATLAS_START"] == "chats" ? .chats : .category(.all)
    @State private var search = ""
    @State private var sort: SortOrder = .recent
    @State private var selection: Project.ID?
    @State private var chatSelection: String?
    @ObservedObject private var chats = ChatStore.shared
    @State private var showInspector = true
    @State private var sidebarOverride: Bool?   // nil = follow the window width
    @FocusState private var searchFocused: Bool

    private func inScope(_ p: Project) -> Bool {
        switch scope {
        case .category(let c): store.matches(p, c)
        case .org(let alias): p.org?.alias == alias
        case .production: p.org?.isSandbox == false
        case .chats: false
        }
    }

    private var visible: [Project] {
        var list = store.projects.filter(inScope)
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
        return list.filter { store.pinned.contains($0.id) } + list.filter { !store.pinned.contains($0.id) }
    }

    /// ATLAS_SELECT=first preselects the first item (used for screenshots).
    private static let selectFirst = ProcessInfo.processInfo.environment["ATLAS_SELECT"] == "first"
    private var selected: Project? {
        store.projects.first { $0.id == selection } ?? (Self.selectFirst ? visible.first : nil)
    }

    var body: some View {
        if Neo.style == .glass { glassBody } else { customBody }
    }

    // MARK: Liquid Glass — Apple's own window structure, so macOS draws the glass itself:
    // floating glass sidebar (NavigationSplitView), glass toolbar with grouped controls,
    // toolbar search, and a native inspector. Content stays on the plain window background.

    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var detailWidth: CGFloat = 900

    private var glassTitle: String {
        switch scope {
        case .category(let c): c.rawValue
        case .org(let a): a
        case .production: "Touching Production"
        case .chats: "Claude Chats"
        }
    }

    private var glassSubtitle: String {
        if scope == .chats { return "\(chats.chats.count) chats" }
        let n = visible.count
        return store.scanning ? "Scanning…" : "\(n) project\(n == 1 ? "" : "s")"
    }

    private var glassBody: some View {
        NavigationSplitView(columnVisibility: $columns) {
            GlassSidebar(scope: $scope)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if scope == .chats {
                        ChatsPage(search: search, selection: $chatSelection)
                    } else {
                        StatsRow(scope: $scope, width: detailWidth - 48)
                        grid
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 20)
            }
            .contentMargins(.bottom, scope == .chats ? 0 : 110, for: .scrollContent)
            .background(Color(nsColor: .windowBackgroundColor))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
            .overlay(alignment: .bottom) {
                if scope != .chats { GlassCategoryBar(scope: $scope) }
            }
            .navigationTitle(glassTitle)
            .navigationSubtitle(glassSubtitle)
            .searchable(text: $search, placement: .toolbar, prompt: scope == .chats ? "Search chats" : "Search projects, orgs, users")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Picker("Sort By", selection: $sort) {
                            ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                    .help("Sort: \(sort.rawValue)")
                    if store.scanning {
                        ProgressView().controlSize(.small).help("Scanning…")
                    } else {
                        Button { store.scan() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                            .keyboardShortcut("r")
                            .help("Rescan (⌘R)")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { withAnimation { showInspector.toggle() } } label: {
                        Label("Details", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i")
                    .help("Show or hide details (⌘I)")
                }
            }
            .inspector(isPresented: $showInspector) {
                inspector(onClose: nil)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var toastView: some View {
        if let t = store.toast {
            Text(t.text)
                .font(Neo.display(15))
                .foregroundStyle(t.ok ? Neo.ink : Neo.onRed)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .modifier(ChromeSurface(fill: t.ok ? Neo.green : Neo.red))
                .rotationEffect(.degrees(Neo.tilt(-1.5)))
                .padding(.bottom, 28)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var customBody: some View {
        GeometryReader { geo in
            let mode = LayoutMode(width: geo.size.width)
            let sidebar = sidebarOverride ?? mode.autoSidebar
            let docked = mode.inspectorDocked(sidebar: sidebar)
            let mainW = geo.size.width - (sidebar ? LayoutMode.sidebarW + 3 : 0)
                - (showInspector && docked ? LayoutMode.inspectorW + 3 : 0)

            HStack(spacing: 0) {
                if sidebar {
                    Sidebar(scope: $scope)
                        .frame(width: LayoutMode.sidebarW)
                        .transition(.move(edge: .leading))
                    Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(width: Neo.rule)
                }

                ZStack(alignment: .trailing) {
                    mainColumn(width: mainW, sidebar: sidebar)

                    // Narrow window: inspector floats over the content instead of squeezing it.
                    if showInspector && !docked {
                        Color.black.opacity(0.18)
                            .onTapGesture { withAnimation(.snappy) { showInspector = false } }
                            .transition(.opacity)
                        HStack(spacing: 0) {
                            Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(width: Neo.rule)
                            inspector(onClose: { withAnimation(.snappy) { showInspector = false } })
                                .frame(width: min(LayoutMode.inspectorW, mainW - 40))
                        }
                        .background(Rectangle().fill(Neo.isBrutal ? Neo.ink : .clear).offset(x: -6))
                        .shadow(color: .black.opacity(Neo.isBrutal ? 0 : 0.3), radius: 20)
                        .transition(.move(edge: .trailing))
                    }
                }
                .frame(maxWidth: .infinity)
                .clipped()

                if showInspector && docked {
                    Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(width: Neo.rule)
                    inspector(onClose: nil)
                        .frame(width: LayoutMode.inspectorW)
                        .transition(.move(edge: .trailing))
                }
            }
            .background {
                // Keyboard shortcuts with no visible control
                Button("Search") { searchFocused = true }.keyboardShortcut("k").hidden()
                Button("Find") { searchFocused = true }.keyboardShortcut("f").hidden()
                Button("Toggle Details") { withAnimation(.snappy) { showInspector.toggle() } }.keyboardShortcut("i").hidden()
                Button("Toggle Sidebar") { withAnimation(.snappy) { sidebarOverride = !sidebar } }.keyboardShortcut("0").hidden()
            }
            .onChange(of: mode.autoSidebar) { _, _ in sidebarOverride = nil }
            .onChange(of: chats.focusFolder) { _, f in
                if f != nil { withAnimation(.snappy) { scope = .chats; chatSelection = nil; search = "" } }
            }  // crossing the breakpoint resets a manual toggle
            .onAppear { if !mode.inspectorDocked(sidebar: sidebar) { showInspector = false } }
        }
        .overlay(alignment: .bottom) { toastView }
        .background(ThemeBackground())
        .foregroundStyle(Neo.ink)
        .ignoresSafeArea()
        .preferredColorScheme(Themes.current.dark ? .dark : .light)
    }

    /// Details pane: the selected chat on the chats page, otherwise the selected project.
    @ViewBuilder private func inspector(onClose: (() -> Void)?) -> some View {
        if scope == .chats {
            ScrollView {
                if let c = chats.chats.first(where: { $0.id == chatSelection }) ?? (Self.selectFirst ? chats.chats.first : nil) {
                    ChatDetail(chat: c)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Neo.caps("PICK A CHAT")).font(Neo.display(24))
                        Text("Click a chat to read it here. Double-click, or press Resume, to continue it in a terminal.").font(Neo.mono(12))
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .brutal(Neo.violet)
                    .padding(.horizontal, 18).padding(.top, 48)
                }
            }
            .modifier(PaneBackground(edge: .trailing))
            .overlay(alignment: .topLeading) {
                if let onClose {
                    NeoIconButton(symbol: "xmark", help: "Close details", fill: Neo.card, action: onClose)
                        .padding(.leading, 18).padding(.top, 10)
                }
            }
        } else {
            Inspector(project: selected, onClose: onClose)
        }
    }

    private func mainColumn(width: CGFloat, sidebar: Bool) -> some View {
        VStack(spacing: 0) {
             header(width: width, sidebar: sidebar) 
            Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(height: Neo.rule)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                  if scope == .chats {
                    ChatsPage(search: search, selection: $chatSelection)
                  } else {
                    StatsRow(scope: $scope, width: width - (width < 600 ? 32 : 52))
                    FilterChips(scope: $scope)
                    HStack(alignment: .firstTextBaseline) {
                        Text(Neo.caps(scope.title)).font(Neo.display(Neo.isApple ? 20 : 22)).lineLimit(1).minimumScaleFactor(0.7)
                        if Neo.isApple {
                            Text("\(visible.count)").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                        } else {
                            Text("\(visible.count)").font(Neo.mono(14, .bold))
                                .padding(.horizontal, 6).brutal(Neo.yellow, shadow: 2, border: 2)
                        }
                        Spacer()
                    }
                    grid
                  }
                }
                .padding(.horizontal, width < 600 ? 16 : 26).padding(.top, 24).padding(.bottom, 40)
            }
        }
        .overlay(alignment: .bottomTrailing) {
        }
    }

    private func header(width: CGFloat, sidebar: Bool) -> some View {
        let compact = width < 880
        return HStack(spacing: compact ? 10 : 16) {
            NeoIconButton(symbol: "sidebar.left", help: "Show or hide sidebar (⌘0)", fill: sidebar ? Neo.yellow : Neo.card) {
                withAnimation(.snappy) { sidebarOverride = !sidebar }
            }
            if !compact {
                Group {
                    if Neo.isApple { Text("Atlas").font(.system(size: 20, weight: .bold)) }
                    else { Sticker(text: "ATLAS", fill: Neo.yellow, fg: Neo.ink, size: 22, angle: -2) }
                }
                .fixedSize()
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .heavy))
                TextField(compact ? "search…" : "search projects, orgs, users…", text: $search)
                    .textFieldStyle(.plain)
                    .font(Neo.display(16, .medium))
                    .focused($searchFocused)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)) }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
                if !compact {
                    Text("⌘K").font(Neo.mono(11, .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .clipShape(Neo.shape(0.3))
                        .overlay(Neo.shape(0.3).strokeBorder(Neo.isBrutal ? Neo.ink : Neo.line, lineWidth: Neo.lineW(2)))
                }
            }
            .padding(.horizontal, 14).frame(height: 44)
            .frame(minWidth: 120, maxWidth: 520)
            .modifier(ChromeSurface())
            .layoutPriority(1)

            Spacer(minLength: 0)

            // Click cycles the sort order; right-click lists them all.
            Button {
                let all = SortOrder.allCases
                sort = all[(all.firstIndex(of: sort)! + 1) % all.count]
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .heavy))
                    if !compact { Text(Neo.isApple ? sort.rawValue : sort.rawValue.uppercased()).font(Neo.mono(11, .bold)) }
                }
            }
            .buttonStyle(NeoButtonStyle(fill: Neo.card, shadow: 4, hPad: compact ? 9 : 11, vPad: 9))
            .fixedSize()
            .help("Sort: \(sort.rawValue) (click to change)")
            .contextMenu {
                Picker("Sort", selection: $sort) {
                    ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            }

            Button { store.scan() } label: {
                HStack(spacing: 6) {
                    if store.scanning { ProgressView().controlSize(.small).tint(Neo.isBrutal ? Neo.yellow : Neo.onInk) }
                    if compact { if !store.scanning { Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .heavy)) } }
                    else { Text(store.scanning ? "SCANNING" : "RESCAN ↻") }
                }
            }
            .buttonStyle(NeoButtonStyle(fill: Neo.ink, fg: Neo.isBrutal ? Neo.yellow : Neo.onInk, shadow: 4, shadowColor: Neo.isBrutal ? Neo.pink : Neo.ink, font: Neo.display(15), hPad: compact ? 11 : 16, vPad: 8))
            .keyboardShortcut("r")
            .help("Rescan (⌘R)")
            .fixedSize()

            NeoIconButton(symbol: "sidebar.right", help: "Show or hide details (⌘I)", fill: showInspector ? Neo.yellow : Neo.card) {
                withAnimation(.snappy) { showInspector.toggle() }
            }
        }
        // Leave room for the window's traffic lights when the sidebar is hidden.
        .padding(.leading, sidebar ? 22 : 84).padding(.trailing, compact ? 16 : 26)
        .padding(.top, 22).padding(.bottom, 18)
    }

    @ViewBuilder private var grid: some View {
        if store.projects.isEmpty && store.scanning {
                            EmptyBox(title: "SCANNING YOUR MAC…", text: "Looking for Salesforce, Mac, Android and web projects.", fill: Neo.yellow)
            
        } else if visible.isEmpty {
            EmptyBox(title: search.isEmpty ? "NOTHING HERE" : "NO MATCHES",
                     text: search.isEmpty ? "Try another category or add a folder to scan." : "Nothing matches “\(search)”.",
                     fill: Neo.pink)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 282), spacing: 22, alignment: .top)], alignment: .leading, spacing: 24) {
                ForEach(visible) { p in
                    Group {
                        if Neo.style == .glass {
                            GlassProjectCard(project: p, selected: p.id == selection, pinned: store.pinned.contains(p.id))
                        } else {
                            ProjectCard(project: p, selected: p.id == selection, pinned: store.pinned.contains(p.id))
                        }
                    }
                        .onTapGesture(count: 2) { Actions.open(p, in: .preferred(for: p.kind)) }
                        .simultaneousGesture(TapGesture().onEnded { selection = p.id; withAnimation(.snappy) { showInspector = true } })
                        .contextMenu { ProjectMenu(project: p) }
                }
            }
            .padding(.trailing, 8)
        }
    }
}

struct EmptyBox: View {
    let title: String, text: String, fill: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Neo.caps(title)).font(Neo.display(Neo.isApple ? 20 : 26))
            Text(text).font(Neo.mono(13))
        }
        .padding(22).frame(maxWidth: 520, alignment: .leading)
        .brutal(fill)
    }
}

// MARK: - Stats & filters

struct StatsRow: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var scope: Scope
    /// Width available to the row; decides between one row and a grid.
    var width: CGFloat = 1000

    var body: some View {
        let orgs = Set(store.projects.compactMap { $0.org?.alias }).count
        let prod = store.projects.filter { $0.org?.isSandbox == false }.count
        let mac = store.projects.filter { $0.kind.category == .mac }
        let installed = mac.filter { $0.installedApp != nil }.count
        // Hero tile: solid ink, except on glass where a frosted pane reads better than a white slab.
        let heroFill = Neo.style == .glass ? Neo.card : Neo.ink
        let heroText = Neo.style == .glass ? Neo.ink : Neo.onInk

        if Neo.isApple {
            return AnyView(appleStats(orgs: orgs, prod: prod, mac: mac.count, installed: installed))
        }
        let big = Button { scope = .category(.all) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.roots.count == 1 ? store.roots[0].path.replacingOccurrences(of: NSHomeDirectory(), with: "~") : "\(store.roots.count) folders")
                    .font(Neo.mono(11, .bold)).foregroundStyle(Neo.isBrutal ? Neo.yellow : heroText.opacity(0.7)).lineLimit(1)
                Text("\(store.projects.count)").font(Neo.display(52)).foregroundStyle(heroText)
                Text("PROJECTS FOUND").font(Neo.display(15)).foregroundStyle(heroText).lineLimit(1)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .brutal(heroFill, shadow: 6, shadowColor: Neo.isBrutal ? Neo.blue : Neo.ink)
        }
        .buttonStyle(.plain)

        let tiles = Group {
            StatTile(n: orgs, label: "SF ORGS", sub: "connected", fill: Neo.blue) { scope = .category(.salesforce) }
            StatTile(n: prod, label: "TOUCH PROD", sub: "deploy carefully!", fill: Neo.red) { scope = .production }
            StatTile(n: mac.count, label: "MAC APPS", sub: "\(installed) installed", fill: Neo.violet) { scope = .category(.mac) }
        }

        return AnyView(Group {
            if width >= 820 {
                HStack(alignment: .top, spacing: 18) {
                    big.frame(minWidth: 220, maxWidth: .infinity).layoutPriority(1)
                    tiles
                }
            } else if width >= 520 {
                VStack(alignment: .leading, spacing: 18) {
                    big
                    HStack(alignment: .top, spacing: 18) { tiles }
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    big
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 18) { tiles }
                }
            }
        })
    }

    /// Smart-list tiles like Reminders: icon top-left, count top-right, label below.
    private func appleStats(orgs: Int, prod: Int, mac: Int, installed: Int) -> some View {
        let cols = width >= 820 ? 4 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: cols), spacing: 16) {
            GlassStatTile(symbol: "square.stack.3d.up.fill", color: Color(nsColor: .systemIndigo), n: store.projects.count, label: "All Projects") { scope = .category(.all) }
            GlassStatTile(symbol: "cloud.fill", color: Color(nsColor: .systemBlue), n: orgs, label: "Salesforce Orgs") { scope = .category(.salesforce) }
            GlassStatTile(symbol: "exclamationmark.triangle.fill", color: Color(nsColor: .systemRed), n: prod, label: "Production") { scope = .production }
            GlassStatTile(symbol: "macwindow", color: Color(nsColor: .systemPurple), n: mac, label: "Mac Apps · \(installed) installed") { scope = .category(.mac) }
        }
    }
}

struct AppleTile: View {
    let symbol: String, color: Color, n: Int, label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(color.gradient, in: Circle())
                    Spacer()
                    Text("\(n)").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                }
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Neo.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct StatTile: View {
    let n: Int, label: String, sub: String, fill: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(n)").font(Neo.display(40))
                Text(label).font(Neo.display(14)).lineLimit(1).minimumScaleFactor(0.8)
                Text(sub).font(Neo.mono(11)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(minWidth: 130, maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .brutal(fill)
        }
        .buttonStyle(.plain)
    }
}

struct FilterChips: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var scope: Scope
    var body: some View {
                    chips
        
    }

    private var chips: some View {
        FlowLayout(spacing: 12) {
            ForEach(Category.allCases) { c in
                let n = store.count(c)
                if n > 0 || c == .all {
                    let on = scope == .category(c)
                    Button { scope = .category(c) } label: {
                        Text(Neo.isApple ? "\(c == .all ? "All" : c.rawValue)  \(n)" : "\(c == .all ? "ALL" : c.rawValue.uppercased()) \(n)")
                    }
                    .buttonStyle(NeoButtonStyle(fill: on ? Neo.ink : (c == .all || Neo.isApple ? Neo.card : c.neo), fg: on ? Neo.onInk : Neo.ink,
                                                shadow: on ? 0 : 3, font: Neo.display(14), hPad: 12, vPad: 6))
                    .offset(x: on && Neo.isBrutal ? 3 : 0, y: on && Neo.isBrutal ? 3 : 0)
                }
            }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var store: ProjectStore
    @ObservedObject private var chats = ChatStore.shared
    @Binding var scope: Scope

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("CLAUDE CODE") {
                    SidebarRow(label: "Chats", swatch: Neo.violet, count: "\(chats.chats.count)",
                               selected: scope == .chats, symbol: "bubble.left.and.bubble.right") {
                        ChatStore.shared.focusFolder = nil
                        scope = .chats
                    }
                }
                section("LIBRARY") {
                    ForEach(Category.allCases) { c in
                        let n = store.count(c)
                        if c == .all || c == .pinned || n > 0 {
                            SidebarRow(label: c.rawValue, swatch: c == .all ? Neo.card : c.neo, count: "\(n)",
                                       selected: scope == .category(c), symbol: c.symbol) { scope = .category(c) }
                        }
                    }
                }
                if !orgs.isEmpty {
                    section("SALESFORCE ORGS") {
                        ForEach(orgs, id: \.alias) { org in
                            SidebarRow(label: org.alias, swatch: envColor(org), count: org.envLabel ?? "?",
                                       selected: scope == .org(org.alias), round: true) { scope = .org(org.alias) }
                                .help(org.username ?? "No sf CLI login for this alias")
                        }
                    }
                }
                section("SCANNING") {
                    ForEach(store.roots, id: \.self) { root in
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill").font(.system(size: 11, weight: .bold))
                            Text(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(Neo.mono(11.5, .bold)).lineLimit(1).truncationMode(.middle)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .contextMenu { Button("Stop Scanning This Folder") { store.removeRoot(root) } }
                    }
                                            Button { store.addRoot() } label: { Text("+ ADD FOLDER") }
                            .buttonStyle(NeoButtonStyle(fill: Neo.yellow, shadow: 3, font: Neo.display(13), hPad: 10, vPad: 5))
                            .padding(.top, 4)
                    
                }
                section("THEME") { ThemePicker() }
            }
            .padding(.horizontal, 14).padding(.top, 48).padding(.bottom, 24)
        }
        .modifier(PaneBackground())
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
                            Text(Neo.caps(title)).font(Neo.mono(10.5, .bold)).tracking(Neo.track(1.2)).opacity(0.7).padding(.leading, 8).padding(.bottom, 4)
            
            content()
        }
    }

    private var orgs: [OrgInfo] {
        var seen = Set<String>()
        return store.projects.compactMap(\.org).filter { seen.insert($0.alias).inserted }
            .sorted { ($0.isSandbox == false ? 0 : 1, $0.alias.lowercased()) < ($1.isSandbox == false ? 0 : 1, $1.alias.lowercased()) }
    }
}

/// Liquid Glass sidebar: a plain source list; macOS 26 floats it on glass like Finder or Mail.
struct GlassSidebar: View {
    @EnvironmentObject var store: ProjectStore
    @ObservedObject private var chats = ChatStore.shared
    @Binding var scope: Scope
    @AppStorage(Themes.defaultsKey) private var themeID = AppTheme.neo.id

    private var orgs: [OrgInfo] {
        var seen = Set<String>()
        return store.projects.compactMap(\.org).filter { seen.insert($0.alias).inserted }
            .sorted { ($0.isSandbox == false ? 0 : 1, $0.alias.lowercased()) < ($1.isSandbox == false ? 0 : 1, $1.alias.lowercased()) }
    }

    var body: some View {
        List(selection: Binding(get: { Optional(scope) }, set: { if let s = $0 { scope = s } })) {
            Section("Claude Code") {
                Label("Chats", systemImage: "bubble.left.and.bubble.right")
                    .badge(chats.chats.count)
                    .tag(Scope.chats)
            }
            Section("Library") {
                ForEach(Category.allCases) { c in
                    let n = store.count(c)
                    if c == .all || c == .pinned || n > 0 {
                        Label(c.rawValue, systemImage: c.symbol).badge(n).tag(Scope.category(c))
                    }
                }
            }
            if !orgs.isEmpty {
                Section("Salesforce Orgs") {
                    ForEach(orgs, id: \.alias) { org in
                        Label {
                            Text(org.alias)
                        } icon: {
                            Image(systemName: org.isSandbox == false ? "exclamationmark.triangle.fill" : "cloud")
                                .foregroundStyle(org.isSandbox == false ? Color(nsColor: .systemRed) : Color.secondary)
                        }
                        .badge(Text(org.envLabel == "PROD" ? "Prod" : (org.envLabel ?? "")))
                        .tag(Scope.org(org.alias))
                        .help(org.username ?? "No sf CLI login for this alias")
                    }
                }
            }
            Section("Scanning") {
                ForEach(store.roots, id: \.self) { root in
                    Label(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                        .contextMenu { Button("Stop Scanning This Folder") { store.removeRoot(root) } }
                }
                Button { store.addRoot() } label: { Label("Add Folder…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section("Appearance") {
                ForEach(Themes.all) { t in
                    Button { Themes.select(t) } label: {
                        Label(t.name, systemImage: themeID == t.id ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.sidebar)
    }
}

struct SidebarRow: View {
    let label: String
    let swatch: Color
    let count: String
    let selected: Bool
    var round = false
    var symbol: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
         classic 
    }

    private var classic: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Group {
                    if round || !Neo.isBrutal { Circle().fill(swatch).overlay(Circle().strokeBorder(Neo.isBrutal ? Neo.ink : Neo.line, lineWidth: Neo.isBrutal ? 2 : 1)) }
                    else { Rectangle().fill(swatch).overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: 2)) }
                }
                .frame(width: 12, height: 12)
                Text(label).font(Neo.display(14, selected ? .bold : .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(count).font(Neo.mono(10.5, .bold)).opacity(selected ? 1 : 0.7)
            }
            .foregroundStyle(selected && Neo.isBrutal ? Neo.onInk : Neo.ink)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(selected ? Neo.ink.opacity(Neo.isBrutal ? 1 : 0.14) : (hover ? (Neo.isBrutal ? Color.white.opacity(0.7) : Neo.ink.opacity(0.07)) : .clear))
            .clipShape(Neo.shape(0.5))
            .overlay(Neo.shape(0.5).strokeBorder(Neo.ink, lineWidth: hover && !selected && Neo.isBrutal ? 2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Card

struct ProjectCard: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    let selected: Bool
    let pinned: Bool
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Neo.isApple {
                // Apple style: icon tile + quiet type label, no colour band.
                HStack(spacing: 8) {
                    IconTile(symbol: project.kind.symbol, color: project.kind.apple)
                    Text(project.kind.label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                    if let org = project.org, let env = org.envLabel {
                        Text(env == "PROD" ? "Production" : env)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(org.isSandbox == false ? Color(nsColor: .systemRed) : .secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background((org.isSandbox == false ? Color(nsColor: .systemRed) : Color.white).opacity(0.12), in: Capsule())
                    }
                    Spacer()
                    pinButton.foregroundStyle(pinned ? Color(nsColor: .systemYellow) : .secondary)
                }
                .padding(.horizontal, 12).padding(.top, 12)
            } else {
                HStack {
                    Text(project.kind.label.uppercased()).font(Neo.mono(11, .bold)).tracking(0.8).lineLimit(1)
                    Spacer()
                    pinButton
                }
                .padding(.horizontal, 12).frame(height: 30)
                .background(project.kind.neo)
                Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(height: Neo.rule)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(project.name).font(Neo.display(21)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(project.displayPath).font(Neo.mono(10.5)).foregroundStyle(Neo.isApple ? AnyShapeStyle(.secondary) : AnyShapeStyle(Neo.ink.opacity(0.65))).lineLimit(1).truncationMode(.middle)

                if let org = project.org {
                    HStack(spacing: 6) {
                        Image(systemName: "person.fill").font(.system(size: 10, weight: .heavy))
                            .frame(width: 18, height: 18)
                            .background(envColor(org))
                            .clipShape(Neo.shape(0.3))
                        .overlay(Neo.shape(0.3).strokeBorder(Neo.isBrutal ? Neo.ink : Neo.line, lineWidth: Neo.lineW(2)))
                        Text(org.username ?? "NOT LOGGED IN · \(org.alias)")
                            .font(Neo.mono(11.5, .bold)).lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    .help(org.username.map { "Connected as \($0) (alias: \(org.alias))" } ?? "Run: sf org login web -a \"\(org.alias)\"")
                }

                FlowLayout(spacing: 6) {
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, t in t }
                }
                .padding(.top, 2)

                Spacer(minLength: 6)

                                HStack(spacing: 7) {
                    HStack(spacing: 3) {
                        Image(systemName: "clock.fill").font(.system(size: 9, weight: .bold))
                        Text(Neo.isApple ? shortAgo(project.modified).lowercased() : shortAgo(project.modified)).font(Neo.mono(10.5, .bold)).lineLimit(1)
                    }
                    .help(project.modified.map { "Edited " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
                    .fixedSize()
                    Spacer(minLength: 2)
                    NeoIconButton(symbol: "terminal.fill", help: "Open in Terminal") { Actions.terminal(project) }
                        .fixedSize()
                    NeoIconButton(symbol: "folder.fill", help: "Show in Finder") { Actions.reveal(project) }
                    if project.org != nil {
                        NeoIconButton(symbol: "safari.fill", help: "Open org in a browser profile…", fill: Neo.blue) { picking.toggle() }
                            .popover(isPresented: $picking, arrowEdge: .bottom) { OrgOpenPicker(project: project) { picking = false }.environmentObject(store) }
                        NeoIconButton(symbol: "link", help: "Copy org login link (paste in any browser)", fill: Neo.blue) { store.copyOrgLink(project) }
                    }
                    if project.installedApp != nil {
                        NeoIconButton(symbol: "play.fill", help: "Launch app", fill: Neo.green) { Actions.launch(project) }
                    }
                    Button { Actions.open(project, in: .preferred(for: project.kind)) } label: { Text(Neo.isApple ? "Open" : "OPEN →") }
                        .buttonStyle(NeoButtonStyle(fill: Neo.ink, fg: Neo.onInk, shadow: 2.5, shadowColor: project.kind.neo, font: Neo.display(13), hPad: 9, vPad: 5))
                        .help("Open in \(Editor.preferred(for: project.kind).rawValue)")
                }
                
            }
            .padding(12)
        }
        .frame(minHeight: 232, alignment: .top)
        .brutal(Neo.card, shadow: selected ? 8 : 6, shadowColor: selected ? Neo.pink : Neo.ink, border: selected ? 3.5 : 3)
        .overlay(alignment: .topTrailing) {
            if let org = project.org, !Neo.isApple {
                if org.isScratch {
                    Sticker(text: "SCRATCH", fill: Neo.violet, fg: Neo.ink, angle: -5).offset(x: 10, y: -14)
                } else if org.isSandbox == false {
                    Sticker(text: "PROD!").offset(x: 10, y: -14)
                } else if org.isSandbox == true {
                    Sticker(text: "SANDBOX", fill: Neo.green, fg: Neo.ink, angle: -5).offset(x: 10, y: -14)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var pinButton: some View {
        Button { store.togglePin(project) } label: {
            Image(systemName: pinned ? "star.fill" : "star").font(.system(size: 13, weight: Neo.isApple ? .medium : .heavy))
        }
        .buttonStyle(.plain)
        .help(pinned ? "Unpin" : "Pin to top")
        .accessibilityLabel(pinned ? "Unpin" : "Pin to top")
    }

    private var tags: [NeoTag] {
        var t: [NeoTag] = []
        if let org = project.org, let env = org.envLabel, !Neo.isApple {
            t.append(NeoTag(text: env.uppercased(), fill: envColor(org), fg: org.isSandbox == false ? Neo.onRed : Neo.ink))
        }
        if let alias = project.org?.alias { t.append(NeoTag(text: alias, symbol: "at")) }
        if let s = project.stats, s.total > 0 { t.append(NeoTag(text: "\(s.classes) APEX · \(s.lwc) LWC")) }
        if let api = project.apiVersion { t.append(NeoTag(text: "API \(api)")) }
        if project.installedApp != nil { t.append(NeoTag(text: "INSTALLED", fill: Neo.green, symbol: "checkmark")) }
        if let b = project.branch { t.append(NeoTag(text: b, symbol: "arrow.triangle.branch")) }
        t += project.tags.map { NeoTag(text: $0.uppercased()) }
        return t
    }
}

/// Simple wrapping layout for tags and chips.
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
            Menu("Open Org In") {
                ForEach(BrowserProfiles.load().profiles) { b in
                    Button("\(b.name)\(b.email.map { " — \($0)" } ?? "") (\(b.browser.rawValue))") { store.openOrg(project, in: b) }
                }
                Divider()
                Button("Default Browser") { store.openOrg(project, in: nil) }
            }
            Button("Copy Org Login Link") { store.copyOrgLink(project) }
            Button("Copy Instance URL") { store.copyInstanceURL(project) }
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

// MARK: - Inspector (right sidebar)

struct Inspector: View {
    let project: Project?
    var onClose: (() -> Void)?
    var body: some View {
        ScrollView {
            if let project { DetailContent(project: project) }
            else if Neo.isApple {
                // Like ContentUnavailableView: centred symbol and quiet text.
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
                    Text("No Selection").font(.system(size: 17, weight: .semibold))
                    Text("Click a project to see its details. Double-click to open it.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 30).padding(.top, 220).frame(maxWidth: .infinity)
            }
            else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("PICK A PROJECT").font(Neo.display(24))
                    Text("Click a card to see its details here. Double-click to open it in its editor.").font(Neo.mono(12))
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .brutal(Neo.yellow)
                .padding(.horizontal, 18).padding(.top, 48)
            }
        }
        .modifier(PaneBackground(edge: .trailing))
        .overlay(alignment: .topLeading) {
            if let onClose {
                NeoIconButton(symbol: "xmark", help: "Close details", fill: Neo.card, action: onClose)
                    .padding(.leading, 18).padding(.top, 10)
            }
        }
    }
}

struct DetailContent: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header block
            VStack(alignment: .leading, spacing: 6) {
                Text(Neo.isApple ? project.kind.label : project.kind.label.uppercased()).font(Neo.mono(11, .bold)).tracking(Neo.track(1))
                Text(project.name).font(Neo.display(30)).fixedSize(horizontal: false, vertical: true)
                Text(project.displayPath).font(Neo.mono(11)).opacity(0.75).textSelection(.enabled)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .brutal(project.kind.neo)
            .overlay(alignment: .topTrailing) {
                Button { store.togglePin(project) } label: {
                    Image(systemName: store.pinned.contains(project.id) ? "star.fill" : "star").font(.system(size: 15, weight: .heavy))
                }
                .buttonStyle(.plain).padding(12)
                .accessibilityLabel("Pin")
            }

            if let org = project.org, org.isSandbox == false {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Neo.isApple ? "Deploys to production" : "⚠ DEPLOYS TO PRODUCTION").font(Neo.display(17))
                    Text("Default org is a live org. Double-check before you deploy.").font(Neo.mono(11.5))
                }
                .foregroundStyle(Neo.onRed)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .brutal(Neo.red)
            }

            if let s = project.stats, s.total > 0 {
                block("METADATA") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        Stat(value: s.classes, label: "APEX", fill: Neo.blue)
                        Stat(value: s.triggers, label: "TRIGGERS", fill: Neo.violet)
                        Stat(value: s.lwc, label: "LWC", fill: Neo.yellow)
                        Stat(value: s.aura, label: "AURA", fill: Neo.teal)
                        Stat(value: s.flows, label: "FLOWS", fill: Neo.orange)
                        Stat(value: s.objects, label: "OBJECTS", fill: Neo.green)
                    }
                }
            }

            if let org = project.org {
                block("CONNECTED ORG") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text(String((org.username ?? org.alias).prefix(1)).uppercased())
                                .font(Neo.display(20))
                                .frame(width: 40, height: 40)
                                .brutal(envColor(org), shadow: 3, border: 2.5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(org.username ?? "Not logged in").font(Neo.mono(12.5, .bold)).lineLimit(2).textSelection(.enabled)
                                Text("alias \(org.alias)").font(Neo.mono(11)).opacity(0.7)
                            }
                        }
                        if let e = org.envLabel { Row("ENVIRONMENT", e == "PROD" ? "Production" : e) }
                        if let i = org.instanceURL { Row("INSTANCE", i.replacingOccurrences(of: "https://", with: "")) }
                        if let ed = org.edition { Row("EDITION", ed) }
                        if org.username == nil { Row("FIX", "sf org login web -a \"\(org.alias)\"") }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .brutal(Neo.card)
                }
            }

            block("DETAILS") {
                VStack(alignment: .leading, spacing: 9) {
                    if let b = project.branch { Row("GIT BRANCH", b) }
                    if let d = project.modified { Row("LAST EDITED", d.formatted(date: .abbreviated, time: .shortened)) }
                    if let api = project.apiVersion { Row("API VERSION", api) }
                    if !project.tags.isEmpty { Row("TAGS", project.tags.joined(separator: ", ")) }
                    if let app = project.installedApp { Row("INSTALLED", app.path) }
                    Row("LOCATION", project.displayPath)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .brutal(Neo.card)
            }

            block("ACTIONS") {
                VStack(spacing: 11) {
                    let n = ChatStore.shared.count(for: project.url.path)
                    if n > 0 {
                        action("Claude chats (\(n))", "bubble.left.and.bubble.right", Neo.violet) {
                            ChatStore.shared.focusFolder = project.url.path
                        }
                    }
                    ForEach(Editor.options(for: project.kind)) { e in
                        action("Open in \(e.rawValue)", "chevron.left.forwardslash.chevron.right",
                               e == Editor.preferred(for: project.kind) ? Neo.ink : Neo.card,
                               e == Editor.preferred(for: project.kind) ? Neo.onInk : Neo.ink) { Actions.open(project, in: e) }
                    }
                    if project.org != nil {
                        action("Open Org in Browser…", "safari.fill", Neo.blue) { picking.toggle() }
                            .popover(isPresented: $picking, arrowEdge: .leading) { OrgOpenPicker(project: project) { picking = false }.environmentObject(store) }
                        action("Copy Org Login Link", "link", Neo.blue) { store.copyOrgLink(project) }
                        if project.org?.instanceURL != nil {
                            action("Copy Instance URL", "doc.on.doc.fill") { store.copyInstanceURL(project) }
                        }
                    }
                    if project.installedApp != nil { action("Launch \(project.appName ?? "App")", "play.fill", Neo.green) { Actions.launch(project) } }
                    if project.hasBuildScript { action("Build & Install", "hammer.fill", Neo.yellow) { Actions.buildAndInstall(project) } }
                    action("Start Claude Code Here", "sparkles", Neo.orange) { Actions.claude(project) }
                    action("Open in Terminal", "terminal.fill") { Actions.terminal(project) }
                    action("Show in Finder", "folder.fill") { Actions.reveal(project) }
                    action("Copy Path", "doc.on.doc.fill") { Actions.copyPath(project) }
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 44).padding(.bottom, 30)
    }

    private func block<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Neo.caps(title)).font(Neo.mono(10.5, .bold)).tracking(Neo.track(1.2)).opacity(0.7)
            content()
        }
    }

    private func action(_ title: String, _ symbol: String, _ fill: Color = Neo.card, _ fg: Color = Neo.ink, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12, weight: .heavy)).frame(width: 16)
                Text(title)
                Spacer()
                Text("→")
            }
        }
        .buttonStyle(NeoButtonStyle(fill: fill, fg: fg, shadow: 3.5, font: Neo.display(14), hPad: 12, vPad: 8, fullWidth: true))
    }
}

struct Row: View {
    let key: String, value: String
    init(_ key: String, _ value: String) { self.key = key; self.value = value }
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(Neo.caps(key)).font(Neo.mono(9.5, .bold)).tracking(Neo.track(0.8)).opacity(0.6)
            Text(value).font(Neo.display(13.5, .medium)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Stat: View {
    let value: Int, label: String, fill: Color
    var body: some View {
        VStack(spacing: 0) {
            Text("\(value)").font(Neo.display(24)).monospacedDigit()
            Text(label).font(Neo.mono(9, .bold))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9)
        .brutal(fill, shadow: 3, border: 2.5)
    }
}
