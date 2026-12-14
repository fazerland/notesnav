// Builds Resources/AppIcon.icns and docs/icon.png: the Apple Notes icon with a Vim-style "V" badge.
// Run from the repo root: swift scripts/make-icon.swift
// The Notes icon is read from this Mac's Notes.app at build time; it is Apple's artwork.
import AppKit

let notesApp = "/System/Applications/Notes.app"
let size: CGFloat = 1024

/// Draws the Notes icon with the badge into a size x size bitmap.
func render(_ px: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = px / size  // scale from the 1024 design grid

    let base = NSWorkspace.shared.icon(forFile: notesApp)
    base.size = NSSize(width: px, height: px)
    base.draw(in: NSRect(x: 0, y: 0, width: px, height: px))

    // Vim-style badge: green diamond with a dark rim, bottom right.
    let c = NSPoint(x: 720 * s, y: 270 * s), r = 230 * s
    let diamond = NSBezierPath()
    diamond.move(to: NSPoint(x: c.x, y: c.y + r))
    diamond.line(to: NSPoint(x: c.x + r, y: c.y))
    diamond.line(to: NSPoint(x: c.x, y: c.y - r))
    diamond.line(to: NSPoint(x: c.x - r, y: c.y))
    diamond.close()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 18 * s
    shadow.shadowOffset = NSSize(width: 0, height: -8 * s)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(srgbRed: 0.004, green: 0.596, blue: 0.2, alpha: 1).setFill()  // Vim green #019833
    diamond.fill()
    NSGraphicsContext.restoreGraphicsState()
    diamond.lineWidth = 22 * s
    NSColor(srgbRed: 0.0, green: 0.33, blue: 0.1, alpha: 1).setStroke()
    diamond.stroke()

    // The V: two slanted strokes meeting at the bottom.
    let v = NSBezierPath()
    v.move(to: NSPoint(x: c.x - 105 * s, y: c.y + 110 * s))
    v.line(to: NSPoint(x: c.x, y: c.y - 115 * s))
    v.line(to: NSPoint(x: c.x + 105 * s, y: c.y + 110 * s))
    v.lineCapStyle = .round
    v.lineJoinStyle = .round
    v.lineWidth = 78 * s
    NSColor(srgbRed: 0.0, green: 0.25, blue: 0.08, alpha: 1).setStroke()
    v.stroke()
    v.lineWidth = 52 * s
    NSColor.white.setStroke()
    v.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func png(_ rep: NSBitmapImageRep, to path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let fm = FileManager.default
let iconset = NSTemporaryDirectory() + "AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    png(render(CGFloat(pt)), to: "\(iconset)/icon_\(pt)x\(pt).png")
    png(render(CGFloat(pt * 2)), to: "\(iconset)/icon_\(pt)x\(pt)@2x.png")
}
try! fm.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset, "-o", "Resources/AppIcon.icns"]
try! p.run()
p.waitUntilExit()
precondition(p.terminationStatus == 0, "iconutil failed")
png(render(256), to: "docs/icon.png")
print("Wrote Resources/AppIcon.icns and docs/icon.png")
