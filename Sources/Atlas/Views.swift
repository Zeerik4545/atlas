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
        .overlay(alignment: .bottom) {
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
            if Neo.isM3 { m3Header(width: width, sidebar: sidebar) } else { header(width: width, sidebar: sidebar) }
            if Neo.isM3 && store.scanning {
                WavyProgress().padding(.horizontal, width < 600 ? 16 : 26).transition(.opacity)
            }
            Rectangle().fill(Neo.isBrutal ? Neo.ink : Neo.line).frame(height: Neo.rule)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                  if scope == .chats {
                    ChatsPage(search: search, selection: $chatSelection)
                  } else {
                    StatsRow(scope: $scope, width: width - (width < 600 ? 32 : 52))
                    FilterChips(scope: $scope)
                    HStack(alignment: .firstTextBaseline) {
                        Text(Neo.caps(scope.title)).font(Neo.display(Neo.isApple ? 20 : Neo.isM3 ? 40 : 22)).lineLimit(1).minimumScaleFactor(0.7)
                        if Neo.isApple {
                            Text("\(visible.count)").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                        } else if Neo.isM3 {
                            Text("\(visible.count)").font(M3.font(14, weight: 640)).foregroundStyle(M3.onPrimary)
                                .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(M3.primary))
                        } else {
                            Text("\(visible.count)").font(Neo.mono(14, .bold))
                                .padding(.horizontal, 6).brutal(Neo.yellow, shadow: 2, border: 2)
                        }
                        Spacer()
                    }
                    grid
                  }
                }
                .padding(.horizontal, width < 600 ? 16 : 26).padding(.top, 24).padding(.bottom, Neo.isM3 ? 110 : 40)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if Neo.isM3 {
                FABMenu(items: [
                    .init(title: store.scanning ? "Scanning…" : "Rescan", symbol: "arrow.clockwise") { store.scan() },
                    .init(title: "Add folder", symbol: "folder.badge.plus") { store.addRoot() },
                    .init(title: "Sort: \(sort.rawValue)", symbol: "arrow.up.arrow.down") {
                        let all = SortOrder.allCases
                        sort = all[(all.firstIndex(of: sort)! + 1) % all.count]
                    },
                ])
                .padding(22)
            }
        }
    }

    /// Expressive header: a floating toolbar pill holding the controls; the active toggles take
    /// the filled tonal style.
    private func m3Header(width: CGFloat, sidebar: Bool) -> some View {
        let compact = width < 880
        return HStack(spacing: 10) {
            if !compact {
                Text("Atlas").font(M3.emphasized(34)).foregroundStyle(M3.primary).fixedSize()
            }
            HStack(spacing: 6) {
                M3IconButton(symbol: "sidebar.left", help: "Show or hide sidebar (⌘0)",
                             fill: sidebar ? M3.secondaryContainer : .clear, size: 38) {
                    withAnimation(M3.spring) { sidebarOverride = !sidebar }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(M3.onSurfaceVariant)
                    TextField(compact ? "Search" : "Search projects, orgs, users", text: $search)
                        .textFieldStyle(.plain).font(M3.font(15, weight: 460)).focused($searchFocused)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(M3.onSurfaceVariant) }
                            .buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 14).frame(height: 38)
                .background(Capsule().fill(M3.surfaceHigh))
                .frame(minWidth: 120, maxWidth: 460)
                .layoutPriority(1)
                if store.scanning {
                    M3Loader(size: 38).transition(.scale.combined(with: .opacity))
                } else {
                    M3IconButton(symbol: "arrow.clockwise", help: "Rescan (⌘R)", fill: .clear, size: 38) { store.scan() }
                        .keyboardShortcut("r")
                }
                M3IconButton(symbol: "sidebar.right", help: "Show or hide details (⌘I)",
                             fill: showInspector ? M3.secondaryContainer : .clear, size: 38) {
                    withAnimation(M3.spring) { showInspector.toggle() }
                }
            }
            .padding(6)
            .background(Capsule().fill(Neo.card))
            .shadow(color: .black.opacity(M3.dark ? 0.3 : 0.08), radius: 10, y: 3)
            .animation(M3.spring, value: store.scanning)
        }
        .padding(.leading, sidebar ? 22 : 84).padding(.trailing, compact ? 16 : 26)
        .padding(.top, 18).padding(.bottom, 14)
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
            if Neo.isM3 {
                HStack(spacing: 16) {
                    M3Loader(size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Scanning your Mac").font(M3.emphasized(30))
                        Text("Looking for Salesforce, Mac, Android and web projects.").font(M3.font(14)).foregroundStyle(M3.onSurfaceVariant)
                    }
                }
                .padding(24).background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Neo.card))
            } else {
                EmptyBox(title: "SCANNING YOUR MAC…", text: "Looking for Salesforce, Mac, Android and web projects.", fill: Neo.yellow)
            }
        } else if visible.isEmpty {
            EmptyBox(title: search.isEmpty ? "NOTHING HERE" : "NO MATCHES",
                     text: search.isEmpty ? "Try another category or add a folder to scan." : "Nothing matches “\(search)”.",
                     fill: Neo.pink)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 282), spacing: 22, alignment: .top)], alignment: .leading, spacing: 24) {
                ForEach(visible) { p in
                    ProjectCard(project: p, selected: p.id == selection, pinned: store.pinned.contains(p.id))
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
        if Neo.isM3 {
            return AnyView(m3Stats(orgs: orgs, prod: prod, mac: mac.count, installed: installed))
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

    /// Expressive stats: one dominant primary hero with a huge condensed number, and tonal tiles
    /// with mixed corner radii and their own shapes.
    private func m3Stats(orgs: Int, prod: Int, mac: Int, installed: Int) -> some View {
        let hero = Button { scope = .category(.all) } label: {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(store.projects.count)").font(M3.emphasized(104)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text("projects on this Mac").font(M3.font(17, weight: 560))
                }
                Spacer()
            }
            .foregroundStyle(M3.onPrimary)
            .padding(.horizontal, 26).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Oversized shapes cropped by the card, like the M3 Expressive key art.
                Rectangle().fill(M3.primary).overlay {
                    M3Blob(lobes: 12, lobes2: 12, depth: 0.07).fill(M3.onPrimary.opacity(0.13))
                        .frame(width: 300, height: 300).offset(x: 120, y: 40)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    M3Blob(lobes: 4, lobes2: 4, depth: 0.17, rotation: 0.4).fill(M3.tertiaryContainer)
                        .frame(width: 120, height: 120).offset(x: -120, y: -70)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(M3.onPrimary).offset(x: -60, y: 20)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 40, bottomTrailingRadius: 12, topTrailingRadius: 40, style: .continuous))
            }
        }
        .buttonStyle(.plain)

        let tiles = Group {
            M3Tile(n: orgs, label: "Salesforce orgs", symbol: "cloud.fill", lobes: 9, fill: Neo.blue,
                   corners: (28, 12, 28, 28)) { scope = .category(.salesforce) }
            M3Tile(n: prod, label: "Touch production", symbol: "exclamationmark", lobes: 12, fill: M3.errorContainer,
                   corners: (12, 28, 28, 28)) { scope = .production }
            M3Tile(n: mac, label: "Mac apps · \(installed) installed", symbol: "macwindow", lobes: 4, fill: M3.tertiaryContainer,
                   corners: (28, 28, 12, 28)) { scope = .category(.mac) }
        }
        return Group {
            if width >= 980 {
                HStack(alignment: .top, spacing: 12) { hero.frame(maxWidth: .infinity).layoutPriority(1.2); tiles }
            } else {
                VStack(spacing: 12) {
                    hero
                    HStack(spacing: 12) { tiles }
                }
            }
        }
    }

    /// Smart-list tiles like Reminders: icon top-left, count top-right, label below.
    private func appleStats(orgs: Int, prod: Int, mac: Int, installed: Int) -> some View {
        let cols = width >= 820 ? 4 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: cols), spacing: 12) {
            AppleTile(symbol: "folder.fill", color: Color(nsColor: .systemGray), n: store.projects.count, label: "All Projects") { scope = .category(.all) }
            AppleTile(symbol: "cloud.fill", color: Color(nsColor: .systemBlue), n: orgs, label: "Salesforce Orgs") { scope = .category(.salesforce) }
            AppleTile(symbol: "exclamationmark.triangle.fill", color: Color(nsColor: .systemRed), n: prod, label: "Production") { scope = .production }
            AppleTile(symbol: "macwindow", color: Color(nsColor: .systemPurple), n: mac, label: "Mac Apps · \(installed) installed") { scope = .category(.mac) }
        }
    }
}

struct M3Tile: View {
    let n: Int, label: String, symbol: String, lobes: Int, fill: Color
    let corners: (CGFloat, CGFloat, CGFloat, CGFloat)   // tl, tr, br, bl
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                ShapeBadge(symbol: symbol, fill: Neo.card.opacity(0.7), fg: Neo.ink, lobes: lobes, depth: lobes == 12 ? 0.12 : 0.11, size: 40)
                Spacer(minLength: 6)
                Text("\(n)").font(M3.emphasized(58)).monospacedDigit()
                Text(label).font(M3.font(13.5, weight: 560)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Neo.ink)
            .padding(16)
            .frame(minWidth: 130, maxWidth: .infinity, minHeight: 166, alignment: .topLeading)
            .background {
                Rectangle().fill(fill).overlay(alignment: .bottomTrailing) {
                    M3Blob(lobes: lobes, lobes2: lobes, depth: lobes == 12 ? 0.1 : 0.13)
                        .fill(Neo.card.opacity(M3.dark ? 0.1 : 0.5))
                        .frame(width: 150, height: 150).offset(x: 46, y: 46)
                }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: corners.0, bottomLeadingRadius: corners.3,
                                                  bottomTrailingRadius: corners.2, topTrailingRadius: corners.1, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        if Neo.isM3 {
            let cats = Category.allCases.filter { store.count($0) > 0 || $0 == .all }
            ConnectedGroup(items: cats, selected: { if case .category(let c) = scope { return c } else { return nil } }(),
                           title: { "\($0 == .all ? "All" : $0.rawValue)  \(store.count($0))" },
                           pick: { scope = .category($0) })
        } else {
            chips
        }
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
                    if Neo.isM3 {
                        Button { store.addRoot() } label: { Label("Add folder", systemImage: "folder.badge.plus") }
                            .buttonStyle(M3ButtonStyle(fill: M3.tertiaryContainer, fg: M3.onTertiaryContainer, font: M3.font(15, weight: 600),
                                                       hPad: 20, vPad: 14, pressedRoundness: 0.6))
                            .padding(.top, 6)
                    } else {
                        Button { store.addRoot() } label: { Text("+ ADD FOLDER") }
                            .buttonStyle(NeoButtonStyle(fill: Neo.yellow, shadow: 3, font: Neo.display(13), hPad: 10, vPad: 5))
                            .padding(.top, 4)
                    }
                }
                section("THEME") { ThemePicker() }
            }
            .padding(.horizontal, 14).padding(.top, 48).padding(.bottom, 24)
        }
        .modifier(PaneBackground())
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if Neo.isM3 {
                Text(Neo.caps(title)).font(M3.font(13, weight: 640)).foregroundStyle(M3.primary).padding(.leading, 14).padding(.bottom, 4)
            } else {
                Text(Neo.caps(title)).font(Neo.mono(10.5, .bold)).tracking(Neo.track(1.2)).opacity(0.7).padding(.leading, 8).padding(.bottom, 4)
            }
            content()
        }
    }

    private var orgs: [OrgInfo] {
        var seen = Set<String>()
        return store.projects.compactMap(\.org).filter { seen.insert($0.alias).inserted }
            .sorted { ($0.isSandbox == false ? 0 : 1, $0.alias.lowercased()) < ($1.isSandbox == false ? 0 : 1, $1.alias.lowercased()) }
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
        if Neo.isM3 { m3 } else { classic }
    }

    /// Navigation-drawer item: icon (or colour dot), label, count; the active item sits in a
    /// full-height secondary-container pill that springs in.
    private var m3: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: selected ? symbol + ".fill" : symbol)
                        .font(.system(size: 14, weight: .semibold)).frame(width: 20)
                } else {
                    Circle().fill(swatch).frame(width: 10, height: 10).frame(width: 14)
                }
                Text(label).font(M3.font(14.5, weight: selected ? 680 : 480)).lineLimit(1)
                Spacer(minLength: 4)
                Text(count).font(M3.font(symbol == nil ? 11 : 12.5, weight: selected ? 680 : 500, width: symbol == nil ? 80 : 100))
                    .monospacedDigit().opacity(symbol == nil ? 0.75 : 1)
            }
            .foregroundStyle(selected ? M3.onSecondaryContainer : M3.onSurfaceVariant)
            .padding(.horizontal, symbol == nil ? 10 : 14).frame(height: symbol == nil ? 34 : 42)
            .background(Capsule().fill(selected ? M3.secondaryContainer : (hover ? Neo.ink.opacity(0.06) : .clear)))
            .contentShape(Capsule())
            .animation(M3.fast, value: selected)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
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
            } else if Neo.isM3 {
                // Expressive: the type's own shape (cookie, clover, burst…) as the badge.
                // Cover band in the type's colour with its big shape bleeding off the corner.
                ZStack(alignment: .leading) {
                    M3Blob(lobes: project.kind.m3Shape.lobes, lobes2: project.kind.m3Shape.lobes,
                           depth: project.kind.m3Shape.depth, rotation: selected ? .pi / Double(project.kind.m3Shape.lobes) : 0)
                        .fill(Neo.card.opacity(M3.dark ? 0.12 : 0.45))
                        .frame(width: 150, height: 150)
                        .offset(x: 40, y: -18)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .animation(M3.spring, value: selected)
                    HStack(spacing: 10) {
                        ShapeBadge(symbol: project.kind.symbol, fill: Neo.card, fg: Neo.ink,
                                   lobes: project.kind.m3Shape.lobes, depth: project.kind.m3Shape.depth, size: 38, active: selected)
                        Text(project.kind.label).font(M3.font(13.5, weight: 600)).foregroundStyle(Neo.ink).lineLimit(1)
                        Spacer()
                        if let org = project.org { envBadge(org) }
                        pinButton.foregroundStyle(Neo.ink)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 70)
                .background(project.kind.neo)
                .clipped()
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
                Text(project.name).font(Neo.display(Neo.isM3 ? 28 : 21)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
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

                if Neo.isM3 { m3Footer } else {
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
            }
            .padding(Neo.isM3 ? 16 : 12)
        }
        .frame(minHeight: 232, alignment: .top)
        .brutal(Neo.card, shadow: selected ? 8 : 6, shadowColor: selected ? Neo.pink : Neo.ink, border: selected ? 3.5 : 3)
        .overlay(alignment: .topTrailing) {
            if let org = project.org, !Neo.isApple, !Neo.isM3 {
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

    /// Environment as a small expressive shape: burst for production, cookie for sandbox, clover for scratch.
    @ViewBuilder private func envBadge(_ org: OrgInfo) -> some View {
        Group {
            if org.isScratch {
                ShapeBadge(symbol: "sparkles", fill: Neo.violet, fg: Neo.ink, lobes: 4, depth: 0.16, size: 30)
            } else if org.isSandbox == false {
                ShapeBadge(symbol: "exclamationmark", fill: M3.error, fg: M3.dark ? Color(hex: 0x690005) : .white, lobes: 12, depth: 0.12, size: 32)
            } else if org.isSandbox == true {
                ShapeBadge(symbol: "testtube.2", fill: Neo.green, fg: Neo.ink, lobes: 8, depth: 0.1, size: 30)
            }
        }
        .help(org.envLabel.map { $0 == "PROD" ? "Production org" : "\($0) org" } ?? "")
    }

    /// Expressive footer: tonal icon buttons and an Open split button with the editor choices.
    private var m3Footer: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "clock").font(.system(size: 11, weight: .semibold))
                Text(shortAgo(project.modified).lowercased()).font(M3.font(12.5, weight: 560)).monospacedDigit()
            }
            .foregroundStyle(M3.onSurfaceVariant).fixedSize()
            .help(project.modified.map { "Edited " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
            Spacer(minLength: 2)
            M3IconButton(symbol: "terminal", help: "Open in Terminal") { Actions.terminal(project) }
            M3IconButton(symbol: "folder", help: "Show in Finder") { Actions.reveal(project) }
            if project.org != nil {
                M3IconButton(symbol: "safari", help: "Open org in a browser profile…", fill: Neo.blue) { picking.toggle() }
                    .popover(isPresented: $picking, arrowEdge: .bottom) { OrgOpenPicker(project: project) { picking = false }.environmentObject(store) }
                M3IconButton(symbol: "link", help: "Copy org login link (paste in any browser)", fill: Neo.blue) { store.copyOrgLink(project) }
            }
            if project.installedApp != nil {
                M3IconButton(symbol: "play.fill", help: "Launch app", fill: Neo.green) { Actions.launch(project) }
            }
            SplitButton(title: "Open", action: { Actions.open(project, in: .preferred(for: project.kind)) },
                        options: Editor.options(for: project.kind).map { e in ("Open in \(e.rawValue)", { Actions.open(project, in: e) }) })
                .help("Open in \(Editor.preferred(for: project.kind).rawValue); arrow for other editors")
        }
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
            else if Neo.isM3 {
                VStack(spacing: 14) {
                    M3Blob(lobes: 4, lobes2: 4, depth: 0.16).fill(M3.primaryContainer)
                        .frame(width: 96, height: 96)
                        .overlay(Image(systemName: "hand.tap").font(.system(size: 34, weight: .medium)).foregroundStyle(M3.onPrimaryContainer))
                    Text("Pick a project").font(M3.emphasized(30))
                    Text("Click a card to see its details here. Double-click to open it in its editor.")
                        .font(M3.font(14)).foregroundStyle(M3.onSurfaceVariant).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 30).padding(.top, 180).frame(maxWidth: .infinity)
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
