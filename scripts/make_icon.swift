// Draws the app icon and writes AppIcon.icns. Run: swift scripts/make_icon.swift
import AppKit

func drawIcon(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let inset = 100 * s
    let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let body = NSBezierPath(roundedRect: rect, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.18, blue: 0.28, alpha: 1),
                        NSColor(red: 0.07, green: 0.08, blue: 0.14, alpha: 1)])!.draw(in: body, angle: -90)
    // 2x2 grid of project tiles: Salesforce blue, Swift orange, Android green, Web violet
    let colors = [NSColor(red: 0.00, green: 0.63, blue: 0.88, alpha: 1), NSColor(red: 0.96, green: 0.36, blue: 0.22, alpha: 1),
                  NSColor(red: 0.20, green: 0.72, blue: 0.42, alpha: 1), NSColor(red: 0.55, green: 0.40, blue: 0.98, alpha: 1)]
    let tile = 300 * s, gap = 44 * s
    let x0 = rect.midX - tile - gap / 2, y0 = rect.midY - tile - gap / 2
    for i in 0..<4 {
        let r = NSRect(x: x0 + CGFloat(i % 2) * (tile + gap), y: y0 + CGFloat(1 - i / 2) * (tile + gap), width: tile, height: tile)
        let p = NSBezierPath(roundedRect: r, xRadius: 64 * s, yRadius: 64 * s)
        NSGradient(colors: [colors[i].blended(withFraction: 0.25, of: .white)!, colors[i]])!.draw(in: p, angle: -90)
    }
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
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset, "-o", "AppIcon.icns"]
try! task.run(); task.waitUntilExit()
try? fm.removeItem(atPath: iconset)
print("Wrote AppIcon.icns")
