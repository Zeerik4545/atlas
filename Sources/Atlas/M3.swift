import AppKit
import CoreText
import SwiftUI

// Material 3 Expressive pieces for the two Material themes: tonal colour roles, Roboto Flex
// emphasized type, the expressive shape library with morphing, spring motion, and components
// (connected button groups, split button, FAB menu, wavy progress, loading indicator).

enum M3 {
    static var on: Bool { Themes.current.style == .material }
    static var dark: Bool { Themes.current.dark }

    // Colour roles (baseline purple scheme)
    static var primary: Color { dark ? Color(hex: 0xCFBCFF) : Color(hex: 0x65558F) }
    static var onPrimary: Color { dark ? Color(hex: 0x381E72) : .white }
    static var primaryContainer: Color { dark ? Color(hex: 0x4F378B) : Color(hex: 0xE9DDFF) }
    static var onPrimaryContainer: Color { dark ? Color(hex: 0xEADDFF) : Color(hex: 0x22005D) }
    static var secondaryContainer: Color { dark ? Color(hex: 0x4A4458) : Color(hex: 0xE8DEF8) }
    static var onSecondaryContainer: Color { dark ? Color(hex: 0xE8DEF8) : Color(hex: 0x1D192B) }
    static var tertiaryContainer: Color { dark ? Color(hex: 0x6B2C62) : Color(hex: 0xFFD8F4) }
    static var onTertiaryContainer: Color { dark ? Color(hex: 0xFFD8F4) : Color(hex: 0x3B0735) }
    static var error: Color { dark ? Color(hex: 0xFFB4AB) : Color(hex: 0xBA1A1A) }
    static var errorContainer: Color { dark ? Color(hex: 0x93000A) : Color(hex: 0xFFDAD6) }
    static var onErrorContainer: Color { dark ? Color(hex: 0xFFDAD6) : Color(hex: 0x410002) }
    static var surface: Color { Neo.card }
    static var surfaceHigh: Color { dark ? Color(hex: 0x36343B) : Color(hex: 0xECE6F0) }
    static var onSurfaceVariant: Color { dark ? Color(hex: 0xCAC4D0) : Color(hex: 0x49454F) }

    // Motion: expressive spatial spring (bouncy) and a quicker one for small effects.
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.6)
    static let fast = Animation.spring(response: 0.26, dampingFraction: 0.68)

    /// Roboto Flex at a given weight (100–1000) and width (25–151). Emphasized type uses a narrow,
    /// heavy cut, like the condensed clock and title numerals in M3 Expressive.
    static func font(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100) -> Font {
        let key = "\(size)-\(weight)-\(width)"
        if let f = cache[key] { return f }
        let axes: [NSNumber: CGFloat] = [
            NSNumber(value: 0x7767_6874): weight,                 // wght
            NSNumber(value: 0x7764_7468): width,                  // wdth
            NSNumber(value: 0x6F70_737A): min(max(size, 8), 144), // opsz
        ]
        let desc = CTFontDescriptorCreateWithAttributes([
            kCTFontFamilyNameAttribute: "Roboto Flex",
            kCTFontVariationAttribute: axes,
        ] as CFDictionary)
        let f = Font(CTFontCreateWithFontDescriptor(desc, size, nil))
        cache[key] = f
        return f
    }
    private static var cache: [String: Font] = [:]

    /// Big, heavy, condensed — for hero numbers and headlines.
    static func emphasized(_ size: CGFloat) -> Font { font(size, weight: 760, width: 40) }
}

// MARK: - Shapes

/// Polar "blob" from the expressive shape library: a circle with `lobes` bumps of `depth`.
/// Mixing two lobe counts with `mix` lets one shape morph into another (cookie ↔ clover ↔ circle).
struct M3Blob: Shape {
    var lobes: Int = 9
    var lobes2: Int = 9
    var depth: CGFloat = 0.08
    var mix: CGFloat = 0
    var rotation: Double = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, Double>> {
        get { AnimatablePair(depth, AnimatablePair(mix, rotation)) }
        set { depth = newValue.first; mix = newValue.second.first; rotation = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let R = min(rect.width, rect.height) / 2
        var p = Path()
        let n = 180
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 * .pi
            let a = (1 + Double(depth) * Foundation.cos(Double(lobes) * (t + rotation))) / (1 + Double(depth))
            let b = (1 + Double(depth) * Foundation.cos(Double(lobes2) * (t + rotation))) / (1 + Double(depth))
            let r = R * CGFloat(a * (1 - Double(mix)) + b * Double(mix))
            let pt = CGPoint(x: c.x + r * CGFloat(Foundation.cos(t)), y: c.y + r * CGFloat(Foundation.sin(t)))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

extension Kind {
    /// Each type of project gets its own expressive shape and container colour.
    var m3Shape: (lobes: Int, depth: CGFloat) {
        switch category {
        case .salesforce: (9, 0.09)    // cookie
        case .mac: (4, 0.16)           // clover
        case .mobile: (6, 0.1)         // six-sided cookie
        case .web: (12, 0.08)          // soft burst
        case .python: (5, 0.12)        // pentagon-ish
        default: (8, 0.07)
        }
    }
}

/// Rounded rectangle whose corner radius morphs between a pill (1) and a squarer shape.
struct MorphRect: Shape {
    var roundness: CGFloat
    var animatableData: CGFloat { get { roundness } set { roundness = newValue } }
    func path(in r: CGRect) -> Path {
        Path(roundedRect: r, cornerRadius: min(r.width, r.height) / 2 * roundness, style: .continuous)
    }
}

/// Expressive shape badge with an icon; morphs toward a circle and spins a little on hover.
struct ShapeBadge: View {
    let symbol: String
    let fill: Color
    let fg: Color
    var lobes = 9
    var depth: CGFloat = 0.09
    var size: CGFloat = 34
    var active = false
    @State private var hover = false

    var body: some View {
        let lit = hover || active
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(M3Blob(lobes: lobes, lobes2: lobes, depth: lit ? 0.0 : depth, rotation: lit ? .pi / Double(lobes) : 0).fill(fill))
            .animation(M3.spring, value: lit)
            .onHover { hover = $0 }
    }
}

// MARK: - Buttons

/// M3 Expressive button: pill at rest, corners squash toward a rounded square while pressed.
struct M3ButtonStyle: ButtonStyle {
    var fill: Color = M3.secondaryContainer
    var fg: Color = M3.onSecondaryContainer
    var font: Font = M3.font(14, weight: 560)
    var hPad: CGFloat = 16
    var vPad: CGFloat = 10
    var pressedRoundness: CGFloat = 0.38
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(font)
            .foregroundStyle(fg)
            .padding(.horizontal, hPad).padding(.vertical, vPad)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .background(MorphRect(roundness: pressed ? pressedRoundness : 1).fill(fill))
            .overlay(MorphRect(roundness: pressed ? pressedRoundness : 1).fill(M3.dark ? Color.white.opacity(pressed ? 0.1 : 0) : Color.black.opacity(pressed ? 0.08 : 0)))
            .contentShape(MorphRect(roundness: 1))
            .animation(M3.fast, value: pressed)
    }
}

/// Floating action button: 56pt rounded square that turns into a circle when its menu is open.
struct FABStyle: ButtonStyle {
    var open: Bool
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(open ? M3.onPrimary : M3.onPrimaryContainer)
            .frame(width: 56, height: 56)
            .background(RoundedRectangle(cornerRadius: open ? 28 : (pressed ? 22 : 16), style: .continuous)
                .fill(open ? M3.primary : M3.primaryContainer))
            .shadow(color: .black.opacity(M3.dark ? 0.4 : 0.18), radius: 8, y: 3)
            .scaleEffect(pressed ? 0.95 : 1)
            .animation(M3.spring, value: open)
            .animation(M3.fast, value: pressed)
    }
}

/// FAB menu: tonal pills that spring up above the FAB, right-aligned.
struct FABMenu: View {
    struct Item: Identifiable { let id = UUID(); let title: String; let symbol: String; let run: () -> Void }
    let items: [Item]
    @State private var open = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if open {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    Button { withAnimation(M3.spring) { open = false }; item.run() } label: {
                        Label(item.title, systemImage: item.symbol).labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(M3ButtonStyle(fill: M3.primaryContainer, fg: M3.onPrimaryContainer, font: M3.font(15, weight: 600), hPad: 20, vPad: 14))
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity)
                            .animation(M3.spring.delay(Double(items.count - i) * 0.035)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
                }
            }
            Button { withAnimation(M3.spring) { open.toggle() } } label: {
                Image(systemName: "plus").rotationEffect(.degrees(open ? 45 : 0))
            }
            .buttonStyle(FABStyle(open: open))
            .help(open ? "Close" : "Actions")
        }
    }
}

// MARK: - Connected button group

/// Segmented "connected" group: inner corners are tight, the selected item rounds out fully
/// and takes the primary colour, with a check. Corners animate with a spring.
struct ConnectedGroup<Item: Hashable>: View {
    let items: [Item]
    let selected: Item?
    let title: (Item) -> String
    var symbol: ((Item) -> String?)? = nil
    let pick: (Item) -> Void

    var body: some View {
        FlowLayout(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.element) { i, item in
                let on = item == selected
                let first = i == 0, last = i == items.count - 1
                let outer: CGFloat = 20, inner: CGFloat = 6
                Button { withAnimation(M3.spring) { pick(item) } } label: {
                    HStack(spacing: 6) {
                        if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).transition(.scale.combined(with: .opacity)) }
                        else if let s = symbol?(item) { Image(systemName: s).font(.system(size: 12, weight: .semibold)) }
                        Text(title(item)).font(M3.font(14, weight: on ? 640 : 520)).lineLimit(1)
                    }
                    .foregroundStyle(on ? M3.onPrimary : M3.onSecondaryContainer)
                    .padding(.horizontal, on ? 18 : 14).frame(height: 40)
                    .background(UnevenRoundedRectangle(
                        topLeadingRadius: on || first ? outer : inner, bottomLeadingRadius: on || first ? outer : inner,
                        bottomTrailingRadius: on || last ? outer : inner, topTrailingRadius: on || last ? outer : inner,
                        style: .continuous).fill(on ? M3.primary : (M3.dark ? M3.secondaryContainer : Neo.card)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Progress

/// Wavy linear progress (indeterminate): a travelling sine wave in primary over a flat track.
struct WavyProgress: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                let w = g.size.width
                let head = CGFloat((t * 0.45).truncatingRemainder(dividingBy: 1.4)) / 1.4 * (w * 1.4) - w * 0.2
                let start = max(0, head - w * 0.45), end = min(w, head)
                ZStack(alignment: .leading) {
                    Capsule().fill(M3.secondaryContainer).frame(height: 4)
                    if end > start {
                        Wave(phase: t * 6, from: start, to: end)
                            .stroke(M3.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                }
                .frame(height: g.size.height)
            }
        }
        .frame(height: 12)
        .accessibilityLabel("Scanning")
    }

    private struct Wave: Shape {
        var phase: Double
        var from: CGFloat
        var to: CGFloat
        func path(in r: CGRect) -> Path {
            var p = Path()
            let mid = r.midY, amp: CGFloat = 3.5, len: CGFloat = 22
            var x = from
            p.move(to: CGPoint(x: x, y: mid + amp * CGFloat(sin(Double(x / len) * 2 * .pi - phase))))
            while x < to {
                x = min(to, x + 2)
                p.addLine(to: CGPoint(x: x, y: mid + amp * CGFloat(sin(Double(x / len) * 2 * .pi - phase))))
            }
            return p
        }
    }
}

/// M3 Expressive loading indicator: a shape that keeps morphing and turning inside a soft circle.
struct M3Loader: View {
    var size: CGFloat = 48
    var contained = true
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let phase = (sin(t * 2.4) + 1) / 2
            M3Blob(lobes: 7, lobes2: 4, depth: 0.14, mix: CGFloat(phase), rotation: t * 1.3)
                .fill(contained ? M3.onPrimaryContainer : M3.primary)
                .frame(width: size * 0.62, height: size * 0.62)
                .frame(width: size, height: size)
                .background(Circle().fill(contained ? M3.primaryContainer : .clear))
        }
        .accessibilityLabel("Loading")
    }
}

// MARK: - Split button

/// Split button: main action on the left, a narrow chevron segment on the right that opens a
/// menu of alternatives. Inner corners are tight; the chevron spins when open.
struct SplitButton: View {
    let title: String
    let action: () -> Void
    let options: [(String, () -> Void)]
    @State private var open = false

    var body: some View {
        HStack(spacing: 2) {
            Button(action: action) { Text(title) }
                .buttonStyle(SegmentStyle(leading: 18, trailing: 4))
            Button { open.toggle() } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    .rotationEffect(.degrees(open ? 180 : 0)).animation(M3.spring, value: open)
            }
            .buttonStyle(SegmentStyle(leading: 4, trailing: 18, hPad: 9))
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                        Button { open = false; o.1() } label: { Text(o.0).frame(maxWidth: .infinity, alignment: .leading) }
                            .buttonStyle(M3ButtonStyle(fill: M3.surfaceHigh, fg: Neo.ink, font: M3.font(13.5, weight: 520), hPad: 14, vPad: 9,
                                                       pressedRoundness: 0.5, fullWidth: true))
                    }
                }
                .padding(8).frame(width: 220)
            }
        }
        .fixedSize()
    }

    private struct SegmentStyle: ButtonStyle {
        var leading: CGFloat, trailing: CGFloat, hPad: CGFloat = 14
        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(M3.font(13.5, weight: 620))
                .foregroundStyle(M3.onPrimary)
                .padding(.horizontal, hPad).frame(height: 34)
                .background(UnevenRoundedRectangle(
                    topLeadingRadius: pressed ? 10 : leading, bottomLeadingRadius: pressed ? 10 : leading,
                    bottomTrailingRadius: pressed ? 10 : trailing, topTrailingRadius: pressed ? 10 : trailing,
                    style: .continuous).fill(M3.primary))
                .contentShape(Rectangle())
                .animation(M3.fast, value: pressed)
        }
    }
}

/// Small tonal circular icon button (M3 "filled tonal" icon button); squashes when pressed.
struct M3IconButton: View {
    let symbol: String
    let help: String
    var fill: Color = M3.surfaceHigh
    var fg: Color = Neo.ink
    var size: CGFloat = 34
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold)).frame(width: size - 18, height: size - 18)
        }
        .buttonStyle(M3ButtonStyle(fill: fill, fg: fg, hPad: 9, vPad: 9, pressedRoundness: 0.45))
        .help(help)
        .accessibilityLabel(help)
    }
}
