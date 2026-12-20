import SwiftUI
import AppKit

// Liquid Glass, done the way Apple (and Ripple) do it:
// glass is only for the floating layer — toolbar, sidebar, bottom bar, pills and buttons —
// and it sits over vivid content (each card's cover art) that scrolls underneath it,
// so the refraction, specular rim and shadow have something to bend.

private var realGlass: Bool {
    if #available(macOS 26.0, *) { return ProcessInfo.processInfo.environment["ATLAS_NO_GLASS"] == nil }
    return false
}

extension View {
    /// A glass capsule/circle button; tinted + prominent when `prominent`.
    @ViewBuilder func glassButton(prominent: Bool = false, tint: Color? = nil, circle: Bool = false) -> some View {
        if #available(macOS 26.0, *), realGlass {
            let shaped = self.buttonBorderShape(circle ? .circle : .capsule)
            if prominent { shaped.buttonStyle(.glassProminent).tint(tint) } else { shaped.buttonStyle(.glass).tint(tint) }
        } else {
            self.buttonStyle(.plain)
                .padding(.horizontal, circle ? 7 : 12).padding(.vertical, 6)
                .background(prominent ? AnyShapeStyle(tint ?? .accentColor) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
        }
    }

    /// Glass on any shape (pills over cover art).
    @ViewBuilder func glassPill<S: Shape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(macOS 26.0, *), realGlass {
            self.glassEffect(Glass.regular.tint(tint), in: shape)
        } else {
            self.background(tint ?? .clear, in: shape).background(.ultraThinMaterial, in: shape)
        }
    }
}

/// Groups glass shapes so they blend and morph into each other like Apple's toolbars.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26.0, *), realGlass {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Card

/// Album-cover style card: a vivid cover with the project's symbol, glass pills floating on it,
/// and a quiet body underneath.
struct GlassProjectCard: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    let selected: Bool
    let pinned: Bool
    @State private var picking = false
    @State private var hover = false

    private var tint: Color { project.kind.apple }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cover
            VStack(alignment: .leading, spacing: 6) {
                Text(project.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Text(project.displayPath).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                if let org = project.org {
                    Label(org.username ?? "Not logged in · \(org.alias)", systemImage: "person.crop.circle.fill")
                        .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help(org.username.map { "Connected as \($0) (alias: \(org.alias))" } ?? "Run: sf org login web -a \"\(org.alias)\"")
                }
                if !facts.isEmpty {
                    Text(facts.joined(separator: " · ")).font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary).lineLimit(1)
                }
                Spacer(minLength: 8)
                actions
            }
            .padding(14)
        }
        .frame(minHeight: 268, alignment: .top)
        .background(Color.white.opacity(hover ? 0.075 : 0.05), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? tint : Color.white.opacity(0.08), lineWidth: selected ? 2 : 0.5))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .scaleEffect(hover ? 1.012 : 1)
        .animation(.smooth(duration: 0.2), value: hover)
        .onHover { hover = $0 }
        .contentShape(shape)
    }

    // Vivid cover: the kind's colour with Apple's own lighting gradient and a big symbol.
    private var cover: some View {
        ZStack {
            Rectangle().fill(tint.gradient)
            Image(systemName: project.kind.symbol)
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                .offset(x: 70, y: 6)
                .rotationEffect(.degrees(-8))
        }
        .frame(height: 104)
        .clipped()
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Text(project.kind.label).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassPill(Capsule())
                if let org = project.org, let env = org.envLabel {
                    Text(env == "PROD" ? "Production" : env).font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .glassPill(Capsule(), tint: org.isSandbox == false ? Color(nsColor: .systemRed).opacity(0.7) : nil)
                }
            }
            .foregroundStyle(.white)
            .padding(10)
        }
        .overlay(alignment: .topTrailing) {
            Button { store.togglePin(project) } label: {
                Image(systemName: pinned ? "star.fill" : "star").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pinned ? Color(nsColor: .systemYellow) : .white)
            }
            .glassButton(circle: true)
            .help(pinned ? "Unpin" : "Pin")
            .padding(8)
        }
    }

    private var facts: [String] {
        var f: [String] = []
        if let b = project.branch { f.append(b) }
        if project.installedApp != nil { f.append("Installed") }
        if let s = project.stats, s.total > 0 { f.append("\(s.classes) Apex · \(s.lwc) LWC") }
        if let api = project.apiVersion { f.append("API \(api)") }
        f += project.tags
        if let m = project.modified { f.append(m.formatted(.relative(presentation: .named))) }
        return f
    }

    private var actions: some View {
        GlassGroup(spacing: 6) {
            HStack(spacing: 6) {
                iconButton("terminal", "Open in Terminal") { Actions.terminal(project) }
                iconButton("folder", "Show in Finder") { Actions.reveal(project) }
                if project.org != nil {
                    iconButton("safari", "Open org in a browser profile…") { picking.toggle() }
                        .popover(isPresented: $picking, arrowEdge: .bottom) {
                            OrgOpenPicker(project: project) { picking = false }.environmentObject(store)
                        }
                    iconButton("link", "Copy org login link") { store.copyOrgLink(project) }
                }
                if project.installedApp != nil {
                    iconButton("play.fill", "Launch app") { Actions.launch(project) }
                }
                Spacer(minLength: 4)
                Button { Actions.open(project, in: .preferred(for: project.kind)) } label: {
                    Text("Open").font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 4)
                }
                .glassButton(prominent: true, tint: tint)
                .help("Open in \(Editor.preferred(for: project.kind).rawValue)")
            }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 16, height: 16)
        }
        .glassButton(circle: true)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Hero

/// Vivid stat tiles (like Apple Music's hero cards); glass pills float on them.
struct GlassStatTile: View {
    let symbol: String, color: Color, n: Int, label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .glassPill(Circle())
                Spacer(minLength: 0)
                Text("\(n)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(label).font(.system(size: 12.5, weight: .semibold)).opacity(0.85).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: color.opacity(0.35), radius: hover ? 18 : 12, y: 8)
            .scaleEffect(hover ? 1.015 : 1)
            .animation(.smooth(duration: 0.2), value: hover)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Floating bottom bar

/// Floating glass category bar at the bottom of the window (like Ripple's tab bar);
/// the selected item is tinted glass and the shapes morph as the selection moves.
struct GlassCategoryBar: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var scope: Scope
    @Namespace private var ns

    var body: some View {
        let cats = Category.allCases.filter { $0 == .all || store.count($0) > 0 }
        GlassGroup(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(cats) { c in
                    let on = scope == .category(c)
                    Button { withAnimation(.smooth(duration: 0.3)) { scope = .category(c) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: c.symbol).font(.system(size: 17, weight: .semibold))
                            if on { Text(c.rawValue).font(.system(size: 15, weight: .semibold)).lineLimit(1) }
                        }
                        .frame(minWidth: 30, minHeight: 30)
                        .padding(.horizontal, on ? 8 : 4)
                    }
                    .glassButton(prominent: on, tint: on ? .accentColor : nil)
                    .controlSize(.large)
                    .help("\(c.rawValue) (\(store.count(c)))")
                }
            }
            .padding(10)
            .glassPill(Capsule())
        }
        .padding(.bottom, 22)
    }
}
