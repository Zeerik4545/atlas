import AppKit
import CoreText
import SwiftUI

/// Design tokens. Every view reads colours, fonts and shapes from here, and they all come from the
/// active `AppTheme`, so switching theme restyles the whole app.
enum Neo {
    static var t: AppTheme { Themes.current }
    static var style: ThemeStyle { t.style }
    static var isBrutal: Bool { t.style == .brutal }
    /// Liquid Glass follows Apple's own app conventions (title case, SF Pro, glass only on controls).
    static var isApple: Bool { t.style == .glass }
    /// 1930s cartoon: wobbly ink, sepia film, bouncy presses.
    static var isVintage: Bool { t.style == .vintage }

    /// Brutal and Material keep shouty labels; the Apple theme uses sentence case.
    static func caps(_ s: String) -> String {
        // Only rewrite shouty labels; leave names like an org alias or git branch as typed.
        guard isApple || isM3, s == s.uppercased(), s.contains(where: \.isLetter) else { return s }
        let fixes = ["sf": "SF", "lwc": "LWC", "api": "API", "prod": "Production", "prod!": "Production", "apex": "Apex",
                     "dx": "DX", "ios": "iOS", "(swiftpm)": "(SwiftPM)", "orgs": "orgs", "mac": "Mac", "salesforce": "Salesforce",
                     "web": "Web", "node": "Node", "python": "Python", "swift": "Swift", "org": "Org", "kotlin": "Kotlin"]
        let words = s.lowercased().split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            fixes[String(w)] ?? String(w)
        }
        var out = words.joined(separator: " ")
        if let f = out.first { out = f.uppercased() + out.dropFirst() }
        return out
    }
    /// Letter spacing for small labels: wide in the loud themes, none in the Apple one.
    static func track(_ v: CGFloat) -> CGFloat { isApple || isM3 ? 0 : v }
    /// Material 3 Expressive themes.
    static var isM3: Bool { t.style == .material }

    static var paper: Color { t.paper }
    static var paper2: Color { t.paper2 }
    static var ink: Color { t.ink }
    static var onInk: Color { t.onInk }
    static var card: Color { t.card }
    static var line: Color { t.line }
    static var yellow: Color { t.yellow }
    static var pink: Color { t.pink }
    static var red: Color { t.red }
    static var onRed: Color { t.onRed }
    static var blue: Color { t.blue }
    static var violet: Color { t.violet }
    static var green: Color { t.green }
    static var orange: Color { t.orange }
    static var teal: Color { t.teal }
    static var sand: Color { t.sand }

    /// Divider thickness between panes and under card bands.
    static var rule: CGFloat { isBrutal ? 3 : (isApple || isM3 ? 0 : 1) }
    /// Outline width: brutal keeps the requested weight, glass uses a hairline, material none.
    static func lineW(_ w: CGFloat) -> CGFloat {
        switch t.style { case .brutal, .vintage: w; case .glass: w > 0 ? 1 : 0; case .material: 0 }
    }
    /// Only neo-brutalism tilts its stickers.
    static func tilt(_ deg: Double) -> Double { isBrutal || isVintage ? deg : 0 }
    static func shape(_ scale: CGFloat = 1) -> RoundedRectangle { RoundedRectangle(cornerRadius: t.radius * scale, style: .continuous) }

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        // Vintage: chunky title-card face for headings, an old-style serif for everything smaller.
        if isVintage { return size >= 19 ? .custom("Ultra", size: size) : .custom("Old Standard TT", size: size).weight(.bold) }
        if isM3 {
            // Emphasized: big text goes narrow and heavy; smaller text stays regular width.
            let w: CGFloat = weight == .heavy || weight == .black ? 850 : weight == .bold ? 700 : weight == .semibold ? 600 : weight == .medium ? 520 : 420
            return size >= 22 ? M3.font(size, weight: max(w, 720), width: 45) : M3.font(size, weight: w, width: 100)
        }
        if let f = t.displayFont { return .custom(f, size: size).weight(weight) }
        return .system(size: size, weight: weight, design: t.rounded ? .rounded : .default)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        if let f = t.monoFont { return .custom(f, size: size).weight(weight) }
        if isApple { return .system(size: size + 1, weight: weight == .bold ? .semibold : .regular) }
        if isM3 { return M3.font(size + 1, weight: weight == .bold ? 600 : 460, width: 100).monospacedDigit() }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    /// Registers the bundled fonts (Contents/Resources/Fonts, or $ATLAS_FONTS for the render harness).
    static func registerFonts() {
        var dirs: [URL] = []
        if let res = Bundle.main.resourceURL { dirs.append(res.appendingPathComponent("Fonts")) }
        if let env = ProcessInfo.processInfo.environment["ATLAS_FONTS"] { dirs.append(URL(fileURLWithPath: env)) }
        for dir in dirs {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "ttf" {
                CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Kind {
    var neo: Color {
        switch self {
        case .sfdx, .sfManifest: Neo.blue
        case .macApp, .swiftPackage, .xcodeMac: Neo.violet
        case .xcodeIOS, .android, .flutter, .reactNative: Neo.green
        case .next, .react, .electron, .vite, .node: Neo.yellow
        case .python: Neo.orange
        case .gradle, .go, .rust: Neo.teal
        case .git: Neo.sand
        }
    }
}

extension Category {
    var neo: Color {
        switch self {
        case .all: Neo.ink
        case .pinned: Neo.pink
        case .salesforce: Neo.blue
        case .mac: Neo.violet
        case .mobile: Neo.green
        case .web: Neo.yellow
        case .python: Neo.orange
        case .other: Neo.teal
        }
    }
}

func envColor(_ org: OrgInfo) -> Color {
    if org.isScratch { return Neo.violet }
    switch org.isSandbox {
    case .some(false): return Neo.red
    case .some(true): return Neo.green
    case nil: return Neo.sand
    }
}

// MARK: - Boxes & buttons (drawn per theme style)

struct Brutal: ViewModifier {
    var fill: Color = Neo.card
    var shadow: CGFloat = 6
    var shadowColor: Color = Neo.ink
    var border: CGFloat = 3
    func body(content: Content) -> some View {
        let highlighted = shadowColor != Neo.ink   // e.g. the selected card's pink shadow
        switch Neo.style {
        case .brutal:
            content
                .background(fill)
                .overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: border))
                .background(Rectangle().fill(shadowColor).offset(x: shadow, y: shadow))
        case .glass:
            content
                .background(fill)
                .clipShape(Neo.shape())
                .overlay(Neo.shape().strokeBorder(highlighted ? Color.accentColor : Neo.line, lineWidth: highlighted ? 2.5 : (border > 0 ? 1 : 0)))
        case .material:
            // Flat tonal surfaces; the selected card gets a primary outline instead of a shadow.
            content
                .background(fill)
                .clipShape(Neo.shape())
                .overlay(Neo.shape().strokeBorder(M3.primary, lineWidth: highlighted ? 3 : 0))
        case .vintage:
            let shape = WobblyRect(radius: 10, seed: border * 7 + shadow)
            content
                .background(fill)
                .clipShape(shape)
                .overlay(shape.stroke(highlighted ? shadowColor : Neo.ink, style: StrokeStyle(lineWidth: highlighted ? border + 1.5 : border, lineCap: .round, lineJoin: .round)))
                .background(shape.fill(Neo.ink.opacity(shadow > 0 ? 0.28 : 0)).offset(x: shadow * 0.6, y: shadow * 0.8))
        }
    }
}

extension View {
    func brutal(_ fill: Color = Neo.card, shadow: CGFloat = 6, shadowColor: Color = Neo.ink, border: CGFloat = 3) -> some View {
        modifier(Brutal(fill: fill, shadow: shadow, shadowColor: shadowColor, border: border))
    }
}

/// A chunky button that presses down onto its shadow (brutal), or a soft pill (glass, material).
struct NeoButtonStyle: ButtonStyle {
    var fill: Color = Neo.card
    var fg: Color = Neo.ink
    var shadow: CGFloat = 4
    var shadowColor: Color = Neo.ink
    var font: Font = Neo.display(14)
    var hPad: CGFloat = 12
    var vPad: CGFloat = 7
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let label = configuration.label
            .font(font)
            .foregroundStyle(fg)
            .padding(.horizontal, hPad).padding(.vertical, vPad)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
        switch Neo.style {
        case .brutal:
            label
                .background(fill)
                .overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: 2.5))
                .background(Rectangle().fill(shadowColor).offset(x: pressed ? 0 : shadow, y: pressed ? 0 : shadow))
                .offset(x: pressed ? shadow : 0, y: pressed ? shadow : 0)
                .contentShape(Rectangle())
        case .glass:
            let prominent = fill == Neo.ink
            label
                .foregroundStyle(prominent ? Color.white : fg)
                .modifier(GlassSurface(tint: prominent ? Color.accentColor : (fill == Neo.card ? nil : fill), shape: Capsule(), interactive: true))
                .scaleEffect(pressed ? 0.96 : 1)
                .contentShape(Capsule())
        case .material:
            // Expressive: pill at rest, corners squash toward a rounded square when pressed.
            let prominent = fill == Neo.ink
            label
                .foregroundStyle(prominent ? M3.onPrimary : fg)
                .background(MorphRect(roundness: pressed ? 0.38 : 1)
                    .fill(prominent ? M3.primary : fill == Neo.card ? M3.surfaceHigh : fill))
                .contentShape(Capsule())
                .animation(M3.fast, value: pressed)
        case .vintage:
            // Rubber-hose squash: wider and shorter while held, springs back on release.
            let shape = WobblyRect(radius: 12, seed: hPad + vPad)
            label
                .background(fill)
                .clipShape(shape)
                .overlay(shape.stroke(Neo.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)))
                .background(shape.fill(Neo.ink.opacity(pressed ? 0 : 0.28)).offset(x: 2, y: 3))
                .scaleEffect(x: pressed ? 1.07 : 1, y: pressed ? 0.88 : 1, anchor: .bottom)
                .animation(.spring(response: 0.25, dampingFraction: 0.45), value: pressed)
                .contentShape(Rectangle())
        }
    }
}

/// Small square icon button.
struct NeoIconButton: View {
    let symbol: String
    let help: String
    var fill: Color = Neo.card
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 14, height: 14)
        }
        .buttonStyle(NeoButtonStyle(fill: fill, shadow: 2.5, hPad: 6, vPad: 6))
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Small bordered tag.
struct NeoTag: View {
    let text: String
    var fill: Color = Neo.card
    var fg: Color = Neo.ink
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(Neo.caps(text)).lineLimit(1)
        }
        .font(Neo.mono(10.5, .bold))
        .foregroundStyle(fg)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Neo.isBrutal || fill != Neo.card ? fill : (Neo.style == .glass ? Color.white.opacity(0.08) : Neo.isM3 ? M3.surfaceHigh : Neo.paper2))
        .clipShape(Neo.shape(0.35))
        .overlay(Neo.shape(0.35).strokeBorder(Neo.isBrutal ? Neo.ink : Neo.line, lineWidth: Neo.lineW(2)))
    }
}

/// Tilted sticker, used for PROD! and the logo.
struct Sticker: View {
    let text: String
    var fill: Color = Neo.red
    var fg: Color = Neo.onRed
    var size: CGFloat = 13
    var angle: Double = 6
    var body: some View {
        if Neo.isVintage {
            // Rubber stamp: ink-coloured letters inside a double frame, slightly faded.
            Text(text)
                .font(.custom("Courier Prime", size: size).weight(.bold))
                .tracking(1.5)
                .foregroundStyle(fill)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Neo.card.opacity(0.85))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(fill, lineWidth: 2.5))
                .overlay(RoundedRectangle(cornerRadius: 1).stroke(fill, lineWidth: 1).padding(3))
                .opacity(0.92)
                .rotationEffect(.degrees(angle * 1.6))
        } else {
            Text(text)
                .font(Neo.display(size))
                .foregroundStyle(fg)
                .padding(.horizontal, Neo.isBrutal ? 8 : 10).padding(.vertical, Neo.isBrutal ? 2 : 3)
                .brutal(fill, shadow: 2.5, border: 2.5)
                .rotationEffect(.degrees(Neo.tilt(angle)))
        }
    }
}

/// Window background: flat paper, or the system window colour for Liquid Glass.
struct ThemeBackground: View {
    var body: some View {
        if Neo.style == .glass {
            Color(nsColor: .windowBackgroundColor)   // plain dark window, like a native app
        } else if Neo.isVintage {
            Neo.paper
        } else {
            Neo.paper
        }
    }
}

func shortAgo(_ date: Date?) -> String {
    guard let date else { return "—" }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .abbreviated
    return f.localizedString(for: date, relativeTo: Date()).uppercased()
        .replacingOccurrences(of: " AGO", with: "").replacingOccurrences(of: "IN ", with: "")
}

// MARK: - Liquid Glass

/// Native Liquid Glass (`glassEffect`, macOS 26+), optionally tinted. Older systems get a frosted material.
struct GlassSurface<S: Shape>: ViewModifier {
    var tint: Color?
    var shape: S
    var interactive = false
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), ProcessInfo.processInfo.environment["ATLAS_NO_GLASS"] == nil {  // env: offscreen renders
            content.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content
                .background(tint ?? .clear)
                .background(.ultraThinMaterial)
                .clipShape(shape)
        }
    }
}

/// Side panes (sidebar, details): flat paper, or a floating glass panel inset from the window edge.
struct PaneBackground: ViewModifier {
    /// Which window edge the pane sits against.
    var edge: HorizontalEdge = .leading
    func body(content: Content) -> some View {
        if Neo.style == .glass {
            content.background {
                Color.clear
                    .modifier(GlassSurface(tint: nil, shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
                    .padding(8)
            }
        } else if Neo.isM3 {
            // Expressive: the pane floats as a rounded surface on the tinted canvas.
            // Navigation-drawer surface: flush with the window edge (so it follows the window's own
            // corners), only the inner corners rounded. Scrollers hidden to keep the edge clean.
            let r: CGFloat = 28
            content
                .scrollIndicators(.never)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: edge == .trailing ? r : 0, bottomLeadingRadius: edge == .trailing ? r : 0,
                                           bottomTrailingRadius: edge == .leading ? r : 0, topTrailingRadius: edge == .leading ? r : 0,
                                           style: .continuous)
                        .fill(Neo.paper2)
                }
                .background(Neo.paper)
        } else {
            content.background(Neo.paper2)
        }
    }
}

/// Floating control surface (search field, toast): glass for the Apple theme, a box otherwise.
struct ChromeSurface: ViewModifier {
    var fill: Color = Neo.card
    var shadow: CGFloat = 5
    func body(content: Content) -> some View {
        if Neo.isApple {
            content.modifier(GlassSurface(tint: fill == Neo.card ? nil : fill, shape: Capsule()))
        } else {
            content.brutal(fill, shadow: shadow)
        }
    }
}

extension Kind {
    /// Solid system colour for the Apple theme's icon tiles.
    var apple: Color {
        switch self {
        case .sfdx, .sfManifest: Color(nsColor: .systemBlue)
        case .macApp, .swiftPackage, .xcodeMac: Color(nsColor: .systemPurple)
        case .xcodeIOS, .android, .flutter, .reactNative: Color(nsColor: .systemGreen)
        case .next, .react, .electron, .vite, .node: Color(nsColor: .systemOrange)
        case .python: Color(nsColor: .systemYellow)
        case .gradle, .go, .rust: Color(nsColor: .systemTeal)
        case .git: Color(nsColor: .systemGray)
        }
    }
}

/// Rounded-square symbol tile, like the icons in System Settings.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
    }
}
