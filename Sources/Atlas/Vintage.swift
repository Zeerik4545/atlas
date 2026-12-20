import AppKit
import SwiftUI

// Pieces for the Vintage Cartoon theme: hand-inked outlines, iris wipe, title card.

/// Rounded rectangle whose edges wobble a little, like a hand-inked outline.
/// The wobble is seeded, so a box keeps the same shape between redraws.
struct WobblyRect: Shape {
    var radius: CGFloat = 10
    var seed: CGFloat = 0
    var amount: CGFloat = 1.3

    private func jitter(_ i: Int) -> CGFloat {
        let v = sin(CGFloat(i) * 12.9898 + seed * 78.233) * 43758.5453
        return (v - v.rounded(.down) - 0.5) * 2 * amount
    }

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        let inset = rect.insetBy(dx: amount, dy: amount)
        var pts: [CGPoint] = []
        var i = 0
        func edge(from a: CGPoint, to b: CGPoint) {
            let len = hypot(b.x - a.x, b.y - a.y)
            let steps = max(2, Int(len / 26))
            let nx = -(b.y - a.y) / max(len, 1), ny = (b.x - a.x) / max(len, 1)
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                let j = s == 0 ? 0 : jitter(i); i += 1
                pts.append(CGPoint(x: a.x + (b.x - a.x) * t + nx * j, y: a.y + (b.y - a.y) * t + ny * j))
            }
        }
        let (minX, minY, maxX, maxY) = (inset.minX, inset.minY, inset.maxX, inset.maxY)
        var p = Path()
        // Straight runs are wobbled; corners stay smooth quarter curves.
        edge(from: CGPoint(x: minX + r, y: minY), to: CGPoint(x: maxX - r, y: minY))
        let top = pts; pts = []
        edge(from: CGPoint(x: maxX, y: minY + r), to: CGPoint(x: maxX, y: maxY - r))
        let right = pts; pts = []
        edge(from: CGPoint(x: maxX - r, y: maxY), to: CGPoint(x: minX + r, y: maxY))
        let bottom = pts; pts = []
        edge(from: CGPoint(x: minX, y: maxY - r), to: CGPoint(x: minX, y: minY + r))
        let left = pts

        p.move(to: top[0])
        top.dropFirst().forEach { p.addLine(to: $0) }
        p.addLine(to: CGPoint(x: maxX - r, y: minY))
        p.addQuadCurve(to: CGPoint(x: maxX, y: minY + r), control: CGPoint(x: maxX, y: minY))
        right.dropFirst().forEach { p.addLine(to: $0) }
        p.addLine(to: CGPoint(x: maxX, y: maxY - r))
        p.addQuadCurve(to: CGPoint(x: maxX - r, y: maxY), control: CGPoint(x: maxX, y: maxY))
        bottom.dropFirst().forEach { p.addLine(to: $0) }
        p.addLine(to: CGPoint(x: minX + r, y: maxY))
        p.addQuadCurve(to: CGPoint(x: minX, y: maxY - r), control: CGPoint(x: minX, y: maxY))
        left.dropFirst().forEach { p.addLine(to: $0) }
        p.addLine(to: CGPoint(x: minX, y: minY + r))
        p.addQuadCurve(to: CGPoint(x: minX + r, y: minY), control: CGPoint(x: minX, y: minY))
        p.closeSubpath()
        return p
    }
}

/// Classic cartoon iris: a black screen with a circular hole that grows to reveal the app.
struct IrisReveal: View, Animatable {
    var progress: CGFloat   // 0 = closed, 1 = fully open
    var animatableData: CGFloat { get { progress } set { progress = newValue } }
    var body: some View {
        GeometryReader { geo in
            let maxR = hypot(geo.size.width, geo.size.height) / 2 + 20
            let r = maxR * progress
            Rectangle().fill(Color(hex: 0x120C07))
                .mask {
                    Rectangle()
                        .overlay(Circle().frame(width: r * 2, height: r * 2).blendMode(.destinationOut))
                        .compositingGroup()
                }
        }
        .allowsHitTesting(progress < 1)
        .accessibilityHidden(true)
    }
}

/// Opening title card shown briefly on launch in the vintage theme.
struct TitleCard: View {
    var body: some View {
        ZStack {
            Color(hex: 0x1A120B)
            VStack(spacing: 14) {
                Text("A PROJECT PICTURE").font(.custom("Courier Prime", size: 15).weight(.bold)).tracking(6)
                    .foregroundStyle(Color(hex: 0xE8D5A8).opacity(0.8))
                Text("ATLAS").font(.custom("Ultra", size: 96))
                    .foregroundStyle(Color(hex: 0xF2E6C9))
                    .shadow(color: Color(hex: 0xC8402F), radius: 0, x: 4, y: 5)
                Text("in full colour").font(.custom("Old Standard TT", size: 20).weight(.bold)).italic()
                    .foregroundStyle(Color(hex: 0xE8B33A))
            }
            .padding(50)
            .overlay(WobblyRect(radius: 22, seed: 3, amount: 2).stroke(Color(hex: 0xE8D5A8), lineWidth: 4))
            .overlay(WobblyRect(radius: 18, seed: 9, amount: 2).stroke(Color(hex: 0xE8D5A8).opacity(0.6), lineWidth: 1.5).padding(10))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Window root: the app plus the vintage theme's iris wipe and launch title card.
struct ThemedRoot: View {
    @AppStorage(Themes.defaultsKey) private var themeID = AppTheme.neo.id
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iris: CGFloat = 1
    @State private var irisOn = false
    @State private var titleCard = Themes.current.style == .vintage

    var body: some View {
        ZStack {
            ContentView().id(themeID)   // redraw everything when the theme changes
            if irisOn { IrisReveal(progress: iris) }
            if titleCard && !reduceMotion { TitleCard().transition(.opacity) }
        }
        .background(WindowChrome(glass: Themes.byID(themeID).style == .glass))
        .onChange(of: themeID) { _, new in
            guard Themes.byID(new).style == .vintage, !reduceMotion else { return }
            iris = 0; irisOn = true
            DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.75)) { iris = 1 } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { irisOn = false }
        }
        .onAppear {
            guard titleCard else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(.easeIn(duration: 0.45)) { titleCard = false } }
        }
    }
}

/// Liquid Glass uses the standard title bar and toolbar (title, glass controls); the other themes
/// draw their own chrome edge to edge under a hidden, transparent title bar.
struct WindowChrome: NSViewRepresentable {
    let glass: Bool
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { apply(v.window) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { DispatchQueue.main.async { apply(v.window) } }
    private func apply(_ w: NSWindow?) {
        guard let w else { return }
        w.titleVisibility = glass ? .visible : .hidden
        w.titlebarAppearsTransparent = !glass
        w.toolbarStyle = .unified
    }
}
