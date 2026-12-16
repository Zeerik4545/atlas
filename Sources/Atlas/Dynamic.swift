import AppKit
import SwiftUI

// Dynamic colour for the Material themes: pick a seed and the whole scheme (primary, secondary,
// tertiary and tinted neutrals) is generated from it at Material 3 tones, light and dark.

enum Seed: String, CaseIterable, Identifiable {
    case purple, blue, teal, green, amber, rose, graphite, custom
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    static var presets: [Seed] { allCases.filter { $0 != .custom } }

    /// CIELAB hue angle and primary chroma.
    var hue: Double {
        switch self {
        case .purple: 300; case .blue: 262; case .teal: 200; case .green: 140
        case .amber: 75; case .rose: 10; case .graphite: 280
        case .custom: Seed.customLCh.h
        }
    }
    var chroma: Double {
        switch self {
        case .graphite: 0
        // Near-grey picks give a monochrome scheme; anything else is lifted to a usable chroma.
        case .custom: Seed.customLCh.c < 6 ? 0 : max(Seed.customLCh.c, 36)
        default: 48
        }
    }

    static let customKey = "m3SeedCustom"
    /// The custom colour as 0xRRGGBB.
    static var customHex: Int { UserDefaults.standard.object(forKey: customKey) as? Int ?? 0x3F8F8A }

    static var customLCh: (c: Double, h: Double) {
        let hex = customHex
        func lin(_ v: Int) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(hex >> 16 & 0xFF), g = lin(hex >> 8 & 0xFF), b = lin(hex & 0xFF)
        let X = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let Y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
        let Z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : (903.3 * t + 16) / 116 }
        let a = 500 * (f(X) - f(Y)), bb = 200 * (f(Y) - f(Z))
        var h = atan2(bb, a) * 180 / .pi
        if h < 0 { h += 360 }
        return (hypot(a, bb), h)
    }

    /// Store a custom colour and switch to it.
    static func setCustom(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return }
        let hex = Int(c.redComponent * 255) << 16 | Int(c.greenComponent * 255) << 8 | Int(c.blueComponent * 255)
        UserDefaults.standard.set(hex, forKey: customKey)
        select(.custom)
    }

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
        let key = "\(seed.rawValue)-\(seed == .custom ? Seed.customHex : 0)-\(dark)"
        if let s = cache[key] { return s }
        let h = seed.hue, c = seed.chroma
        let mono = c == 0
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
        // Wraps onto a second line in the narrow sidebar.
        FlowLayout(spacing: 6) {
            ForEach(Seed.presets) { s in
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
            CustomSeedButton(on: seedRaw == Seed.custom.rawValue)
        }
        .padding(.leading, 8).padding(.top, 6)
    }
}

/// Rainbow swatch that opens the system colour panel; the scheme follows the colour live.
struct CustomSeedButton: View {
    let on: Bool
    var body: some View {
        Button { ColorPanelBridge.shared.open() } label: {
            ZStack {
                if on {
                    M3Blob(lobes: 9, lobes2: 9, depth: 0.1, rotation: .pi / 9)
                        .fill(Color(hex: UInt32(Seed.customHex)))
                    Image(systemName: "eyedropper").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                    Image(systemName: "plus").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Pick any colour")
        .accessibilityLabel("Custom colour")
    }
}

/// Owns the NSColorPanel target. Changes apply after a short pause so dragging around the wheel
/// doesn't rebuild the window on every tick.
@MainActor final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var pending: DispatchWorkItem?

    func open() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.isContinuous = true
        panel.color = NSColor(Color(hex: UInt32(Seed.customHex)))
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFront(nil)
    }

    @objc private func changed(_ panel: NSColorPanel) {
        let color = panel.color
        pending?.cancel()
        let work = DispatchWorkItem { Seed.setCustom(color) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
}
