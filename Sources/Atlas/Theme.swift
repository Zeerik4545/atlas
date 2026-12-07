import AppKit
import CoreText
import SwiftUI

/// Neo-brutalist design tokens: cream paper, black ink, flat bright blocks, hard offset shadows.
enum Neo {
    static let paper = Color(hex: 0xF3EDE2)
    static let paper2 = Color(hex: 0xEAE1D0)
    static let ink = Color(hex: 0x111111)
    static let card = Color.white
    static let yellow = Color(hex: 0xFFD23F)
    static let pink = Color(hex: 0xFF5C8A)
    static let red = Color(hex: 0xFF4D4D)
    static let blue = Color(hex: 0x5B8CFF)
    static let violet = Color(hex: 0xB99CFF)
    static let green = Color(hex: 0x5EE6A0)
    static let orange = Color(hex: 0xFF9A62)
    static let teal = Color(hex: 0x4FD1C5)
    static let sand = Color(hex: 0xD9CFBD)

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .custom("Space Grotesk", size: size).weight(weight)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .custom("JetBrains Mono", size: size).weight(weight)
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

// MARK: - Brutal box & buttons

struct Brutal: ViewModifier {
    var fill: Color = .white
    var shadow: CGFloat = 6
    var shadowColor: Color = Neo.ink
    var border: CGFloat = 3
    func body(content: Content) -> some View {
        content
            .background(fill)
            .overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: border))
            .background(Rectangle().fill(shadowColor).offset(x: shadow, y: shadow))
    }
}

extension View {
    func brutal(_ fill: Color = .white, shadow: CGFloat = 6, shadowColor: Color = Neo.ink, border: CGFloat = 3) -> some View {
        modifier(Brutal(fill: fill, shadow: shadow, shadowColor: shadowColor, border: border))
    }
}

/// A chunky button that presses down onto its shadow.
struct NeoButtonStyle: ButtonStyle {
    var fill: Color = .white
    var fg: Color = Neo.ink
    var shadow: CGFloat = 4
    var shadowColor: Color = Neo.ink
    var font: Font = Neo.display(14)
    var hPad: CGFloat = 12
    var vPad: CGFloat = 7
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(font)
            .foregroundStyle(fg)
            .padding(.horizontal, hPad).padding(.vertical, vPad)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .background(fill)
            .overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: 2.5))
            .background(Rectangle().fill(shadowColor).offset(x: pressed ? 0 : shadow, y: pressed ? 0 : shadow))
            .offset(x: pressed ? shadow : 0, y: pressed ? shadow : 0)
            .contentShape(Rectangle())
    }
}

/// Small square icon button.
struct NeoIconButton: View {
    let symbol: String
    let help: String
    var fill: Color = .white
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
    var fill: Color = .white
    var fg: Color = Neo.ink
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).lineLimit(1)
        }
        .font(Neo.mono(10.5, .bold))
        .foregroundStyle(fg)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(fill)
        .overlay(Rectangle().strokeBorder(Neo.ink, lineWidth: 2))
    }
}

/// Tilted sticker, used for PROD! and the logo.
struct Sticker: View {
    let text: String
    var fill: Color = Neo.red
    var fg: Color = .white
    var size: CGFloat = 13
    var angle: Double = 6
    var body: some View {
        Text(text)
            .font(Neo.display(size))
            .foregroundStyle(fg)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .brutal(fill, shadow: 2.5, border: 2.5)
            .rotationEffect(.degrees(angle))
    }
}

func shortAgo(_ date: Date?) -> String {
    guard let date else { return "—" }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .abbreviated
    return f.localizedString(for: date, relativeTo: Date()).uppercased()
        .replacingOccurrences(of: " AGO", with: "").replacingOccurrences(of: "IN ", with: "")
}
