import SwiftUI

// Dynamic colour for the Material themes: pick a seed and the whole scheme (primary, secondary,
// tertiary and tinted neutrals) is generated from it at Material 3 tones, light and dark.

enum Seed: String, CaseIterable, Identifiable {
    case purple, blue, teal, green, amber, rose, graphite
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    /// CIELAB hue angle and primary chroma.
    var hue: Double {
        switch self {
        case .purple: 300; case .blue: 262; case .teal: 200; case .green: 140
        case .amber: 75; case .rose: 10; case .graphite: 280
        }
    }
    var chroma: Double { self == .graphite ? 0 : 48 }

    static let key = "m3Seed"
    static var current: Seed { Seed(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .purple }

    /// Switch seed and rebuild the active theme so every token picks up the new scheme.
    static func select(_ s: Seed) {
        UserDefaults.standard.set(s.rawValue, forKey: key)
        Themes.select(Themes.byID(Themes.current.id))
    }
}

/// Colour roles for one seed in light or dark.
struct M3Scheme {
    let canvas, pane, card, ink, line: Color
    let primary, onPrimary, primaryContainer, onPrimaryContainer: Color
    let secondaryContainer, onSecondaryContainer: Color
    let tertiaryContainer, onTertiaryContainer: Color
    let surfaceHigh, onSurfaceVariant: Color

    private static var cache: [String: M3Scheme] = [:]

    static func of(_ seed: Seed, dark: Bool) -> M3Scheme {
        let key = "\(seed.rawValue)-\(dark)"
        if let s = cache[key] { return s }
        let h = seed.hue, c = seed.chroma
        let mono = seed == .graphite
        func p(_ t: Double) -> Color { tone(t, c, h) }
        func s(_ t: Double) -> Color { tone(t, mono ? 0 : 16, h) }
        func t3(_ t: Double) -> Color { tone(t, mono ? 0 : 28, h + 60) }
        func n(_ t: Double, _ ch: Double = 5) -> Color { tone(t, mono ? 0 : ch, h) }
        let scheme = dark
            ? M3Scheme(canvas: n(5, 6), pane: n(10, 6), card: n(16, 7), ink: n(90), line: n(30, 8),
                       primary: p(80), onPrimary: p(20), primaryContainer: p(30), onPrimaryContainer: p(90),
                       secondaryContainer: s(30), onSecondaryContainer: s(90),
                       tertiaryContainer: t3(30), onTertiaryContainer: t3(90),
                       surfaceHigh: n(22, 6), onSurfaceVariant: n(80, 8))
            : M3Scheme(canvas: n(86, 14), pane: n(96, 4), card: n(99, 2), ink: n(10), line: n(80, 8),
                       primary: p(40), onPrimary: .white, primaryContainer: p(90), onPrimaryContainer: p(10),
                       secondaryContainer: s(90), onSecondaryContainer: s(10),
                       tertiaryContainer: t3(90), onTertiaryContainer: t3(10),
                       surfaceHigh: n(92, 5), onSurfaceVariant: n(30, 8))
        cache[key] = scheme
        return scheme
    }

    /// CIELAB LCh → sRGB, lowering chroma until the colour fits the gamut. L* is Material's "tone".
    static func tone(_ L: Double, _ C: Double, _ hDeg: Double) -> Color {
        var chroma = C
        while true {
            let h = hDeg * .pi / 180
            let a = chroma * cos(h), b = chroma * sin(h)
            let fy = (L + 16) / 116, fx = fy + a / 500, fz = fy - b / 200
            func finv(_ t: Double) -> Double { let t3 = t * t * t; return t3 > 0.008856 ? t3 : (116 * t - 16) / 903.3 }
            let X = 0.95047 * finv(fx), Y = L > 8 ? fy * fy * fy : L / 903.3, Z = 1.08883 * finv(fz)
            let r = 3.2404542 * X - 1.5371385 * Y - 0.4985314 * Z
            let g = -0.9692660 * X + 1.8760108 * Y + 0.0415560 * Z
            let bl = 0.0556434 * X - 0.2040259 * Y + 1.0572252 * Z
            let inGamut = [r, g, bl].allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 }
            if inGamut || chroma <= 0 {
                func gamma(_ v: Double) -> Double {
                    let c = min(max(v, 0), 1)
                    return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
                }
                return Color(red: gamma(r), green: gamma(g), blue: gamma(bl))
            }
            chroma = max(0, chroma - 1)
        }
    }
}

/// Row of seed swatches; the chosen one becomes a cookie shape.
struct SeedPicker: View {
    @AppStorage(Seed.key) private var seedRaw = Seed.purple.rawValue

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Seed.allCases) { s in
                let on = seedRaw == s.rawValue
                let sc = M3Scheme.of(s, dark: false)
                Button { withAnimation(M3.spring) { Seed.select(s) } } label: {
                    ZStack {
                        M3Blob(lobes: 9, lobes2: 9, depth: on ? 0.1 : 0, rotation: on ? .pi / 9 : 0)
                            .fill(sc.primary)
                        if on {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(sc.primaryContainer, lineWidth: on ? 0 : 3))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(s.name)
                .accessibilityLabel("\(s.name) colour")
            }
        }
        .padding(.leading, 8).padding(.top, 6)
    }
}
