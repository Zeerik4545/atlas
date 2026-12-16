import SwiftUI

enum ThemeStyle { case brutal, glass, material, vintage }

/// One complete look for the app. `Neo.*` tokens read from the active theme.
struct AppTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let style: ThemeStyle
    let dark: Bool
    /// Window background, sidebar/inspector panes, cards.
    let paper: Color, paper2: Color, card: Color
    /// Main text and strong fills; `onInk` is text placed on an ink fill.
    let ink: Color, onInk: Color
    /// Hairline borders (glass, material).
    let line: Color
    /// Accent palette (type colours, tiles, tags).
    let yellow: Color, pink: Color, red: Color, onRed: Color, blue: Color, violet: Color
    let green: Color, orange: Color, teal: Color, sand: Color
    /// nil means the system font (rounded design when `rounded`).
    let displayFont: String?, monoFont: String?
    var rounded = false
    let radius: CGFloat

    static func == (a: AppTheme, b: AppTheme) -> Bool { a.id == b.id }

    static let neo = AppTheme(
        id: "neo", name: "Neo Brutal", style: .brutal, dark: false,
        paper: Color(hex: 0xF3EDE2), paper2: Color(hex: 0xEAE1D0), card: .white,
        ink: Color(hex: 0x111111), onInk: .white, line: Color(hex: 0x111111),
        yellow: Color(hex: 0xFFD23F), pink: Color(hex: 0xFF5C8A), red: Color(hex: 0xFF4D4D), onRed: .white,
        blue: Color(hex: 0x5B8CFF), violet: Color(hex: 0xB99CFF), green: Color(hex: 0x5EE6A0),
        orange: Color(hex: 0xFF9A62), teal: Color(hex: 0x4FD1C5), sand: Color(hex: 0xD9CFBD),
        displayFont: "Space Grotesk", monoFont: "JetBrains Mono", radius: 0)

    /// Native Liquid Glass in dark mode. Accents are tints for glass, so they stay translucent.
    static let glass = AppTheme(
        id: "glass", name: "Liquid Glass", style: .glass, dark: true,
        paper: Color(nsColor: .windowBackgroundColor), paper2: .clear, card: Color.white.opacity(0.055),
        ink: .white, onInk: .white, line: Color.white.opacity(0.09),
        yellow: Color(nsColor: .systemYellow).opacity(0.45), pink: Color(nsColor: .systemPink).opacity(0.5),
        red: Color(nsColor: .systemRed).opacity(0.65), onRed: .white,
        blue: Color(nsColor: .systemBlue).opacity(0.55), violet: Color(nsColor: .systemPurple).opacity(0.55),
        green: Color(nsColor: .systemGreen).opacity(0.5), orange: Color(nsColor: .systemOrange).opacity(0.5),
        teal: Color(nsColor: .systemTeal).opacity(0.5), sand: Color.white.opacity(0.18),
        displayFont: nil, monoFont: nil, radius: 14)

    /// Material 3 Expressive, built from the chosen seed colour (see Dynamic.swift).
    static var material: AppTheme { m3(dark: false) }
    static var materialDark: AppTheme { m3(dark: true) }

    private static func m3(dark: Bool) -> AppTheme {
        let sc = M3Scheme.of(Seed.current, dark: dark)
        return dark
            ? AppTheme(id: "materialDark", name: "Material Expressive Dark", style: .material, dark: true,
                       paper: sc.canvas, paper2: sc.pane, card: sc.card, ink: sc.ink, onInk: sc.onPrimary, line: sc.line,
                       yellow: Color(hex: 0x5A4800), pink: Color(hex: 0x6B2C62), red: Color(hex: 0x93000A), onRed: Color(hex: 0xFFDAD6),
                       blue: Color(hex: 0x264A80), violet: sc.primaryContainer, green: Color(hex: 0x1D5530),
                       orange: Color(hex: 0x713A1A), teal: Color(hex: 0x1C504A), sand: sc.surfaceHigh,
                       displayFont: nil, monoFont: nil, rounded: true, radius: 28)
            : AppTheme(id: "material", name: "Material Expressive", style: .material, dark: false,
                       paper: sc.canvas, paper2: sc.pane, card: sc.card, ink: sc.ink, onInk: .white, line: sc.line,
                       yellow: Color(hex: 0xFFE07D), pink: Color(hex: 0xFFD8F4), red: Color(hex: 0xFFDAD6), onRed: Color(hex: 0x410002),
                       blue: Color(hex: 0xCADCFF), violet: sc.primaryContainer, green: Color(hex: 0xB9EEC4),
                       orange: Color(hex: 0xFFD3BD), teal: Color(hex: 0xB1EAE1), sand: sc.surfaceHigh,
                       displayFont: nil, monoFont: nil, rounded: true, radius: 28)
    }

    /// 1930s rubber-hose cartoon: sepia film, hand-inked outlines, faded watercolour fills.
    static let vintage = AppTheme(
        id: "vintage", name: "Vintage Cartoon", style: .vintage, dark: false,
        paper: Color(hex: 0xE9D9B4), paper2: Color(hex: 0xDCC79C), card: Color(hex: 0xF4E9CF),
        ink: Color(hex: 0x2A1E14), onInk: Color(hex: 0xF4E9CF), line: Color(hex: 0x2A1E14),
        yellow: Color(hex: 0xE8B33A), pink: Color(hex: 0xD9776B), red: Color(hex: 0xC8402F), onRed: Color(hex: 0xF4E9CF),
        blue: Color(hex: 0x6F97B0), violet: Color(hex: 0xA68AA6), green: Color(hex: 0x93AE6E),
        orange: Color(hex: 0xDB8B4A), teal: Color(hex: 0x76A89A), sand: Color(hex: 0xCDB98F),
        displayFont: "Old Standard TT", monoFont: "Courier Prime", radius: 10)
}

enum Themes {
    static var all: [AppTheme] { [.neo, .glass, .material, .materialDark, .vintage] }
    static let defaultsKey = "theme"

    /// The active theme. Set through `select`, which also saves it and redraws the window.
    private(set) static var current: AppTheme = byID(UserDefaults.standard.string(forKey: defaultsKey))

    static func byID(_ id: String?) -> AppTheme { all.first { $0.id == id } ?? .neo }

    static func select(_ theme: AppTheme) {
        current = theme
        UserDefaults.standard.set(theme.id, forKey: defaultsKey)  // @AppStorage observers redraw
    }
}

/// Sidebar section for switching theme.
struct ThemePicker: View {
    @AppStorage(Themes.defaultsKey) private var themeID = AppTheme.neo.id

    var body: some View {
        list
    }

    @ViewBuilder private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Themes.all) { t in
                let on = Themes.current.id == t.id
                Button { withAnimation(.snappy) { Themes.select(t) } } label: {
                    HStack(spacing: 9) {
                        ThemeSwatch(theme: t).frame(width: 30, height: 18)
                        Text(t.name).font(Neo.display(14, on ? .bold : .medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(on ? Neo.ink.opacity(Neo.isBrutal ? 1 : 0.12) : .clear)
                    .foregroundStyle(on && Neo.isBrutal ? Neo.onInk : Neo.ink)
                    .clipShape(Neo.shape(0.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .id(themeID)
        if Themes.current.style == .material {
            SeedPicker()
        }
    }
}

/// Tiny preview chip of a theme: its background with three accent dots.
struct ThemeSwatch: View {
    let theme: AppTheme
    var body: some View {
        ZStack {
            if theme.style == .glass { Color(hex: 0x2B2B2E) } else { theme.paper }
            HStack(spacing: 2) {
                ForEach(Array([theme.blue, theme.yellow, theme.pink].enumerated()), id: \.offset) { _, c in
                    Circle().fill(c).frame(width: 6, height: 6)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.style == .brutal ? 0 : 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.style == .brutal ? 0 : 5, style: .continuous)
            .strokeBorder(theme.style == .brutal ? Color(hex: 0x111111) : Color.primary.opacity(0.25), lineWidth: theme.style == .brutal ? 2 : 1))
    }
}
