// Draws the neo-brutalist app icon and writes AppIcon.icns. Run: swift scripts/make_icon.swift
import AppKit
import CoreText

CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Fonts/SpaceGrotesk.ttf") as CFURL, .process, nil)

func hex(_ h: UInt32) -> NSColor {
    NSColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
}
let ink = hex(0x111111)

func brutalRect(_ r: NSRect, fill: NSColor, shadow: CGFloat, line: CGFloat, radius: CGFloat = 0) {
    ink.setFill()
    NSBezierPath(roundedRect: r.offsetBy(dx: shadow, dy: -shadow), xRadius: radius, yRadius: radius).fill()
    fill.setFill()
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    p.fill()
    ink.setStroke(); p.lineWidth = line; p.stroke()
}

func drawIcon(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024

    // Base tile: cream paper, thick ink border, hard shadow
    let base = NSRect(x: 92 * s, y: 118 * s, width: 812 * s, height: 812 * s)
    brutalRect(base, fill: hex(0xF3EDE2), shadow: 26 * s, line: 30 * s, radius: 150 * s)

    // Three stacked project cards: blue, violet, then yellow on top
    let cw = 440 * s, ch = 330 * s
    let cards: [(NSColor, CGFloat, CGFloat)] = [(hex(0x5B8CFF), 330, 560), (hex(0xB99CFF), 260, 450), (hex(0xFFD23F), 190, 340)]
    for (i, (c, x, y)) in cards.enumerated() {
        let r = NSRect(x: x * s, y: y * s - ch / 2, width: cw, height: ch)
        brutalRect(r, fill: c, shadow: 22 * s, line: 22 * s)
        // header band on each card
        let band = NSRect(x: r.minX, y: r.maxY - 70 * s, width: cw, height: 70 * s)
        ink.setFill(); NSBezierPath(rect: NSRect(x: band.minX, y: band.minY - 11 * s, width: cw, height: 22 * s)).fill()
        if i == 2 {
            // Bold "A" on the front card
            let font = NSFont(name: "Space Grotesk", size: 250 * s) ?? .systemFont(ofSize: 250 * s, weight: .black)
            let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            let attrs: [NSAttributedString.Key: Any] = [.font: bold, .foregroundColor: ink]
            let str = NSAttributedString(string: "A", attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.minY + (r.height - 70 * s - sz.height) / 2 - 6 * s))
        }
    }

    // Tilted pink sticker in the corner
    NSGraphicsContext.current?.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: 735 * s, yBy: 760 * s); t.rotate(byDegrees: -12)
    t.concat()
    brutalRect(NSRect(x: -95 * s, y: -45 * s, width: 190 * s, height: 90 * s), fill: hex(0xFF5C8A), shadow: 14 * s, line: 16 * s)
    let star = NSBezierPath()
    for k in 0..<10 {
        let a = CGFloat(k) * .pi / 5 + .pi / 2
        let rad = (k % 2 == 0 ? 34 : 15) * s
        let pt = NSPoint(x: cos(a) * rad, y: sin(a) * rad)
        k == 0 ? star.move(to: pt) : star.line(to: pt)
    }
    star.close(); ink.setFill(); star.fill()
    NSGraphicsContext.current?.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = "AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! drawIcon(CGFloat(base * scale)).representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(iconset)/\(name)"))
    }
}
try! drawIcon(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon-preview.png"))
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset, "-o", "AppIcon.icns"]
try! task.run(); task.waitUntilExit()
try? fm.removeItem(atPath: iconset)
print("Wrote AppIcon.icns")
