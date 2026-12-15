// Builds Resources/AppIcon.icns and docs/icon.png: vertical slices of the Notes, Reminders and Mail icons
// patched into one, with the "V" from the Vim logo in the lower left.
// Run from the repo root: swift scripts/make-icon.swift
// The app icons are read from this Mac's /System/Applications at build time; they are Apple's artwork.
import AppKit

let notesApp = "/System/Applications/Notes.app"
let size: CGFloat = 1024
/// Opacity of the V over the Notes icon.
let vOpacity: CGFloat = 0.7

/// Draws the Notes icon with the badge into a size x size bitmap.
func render(_ px: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = px / size  // scale from the 1024 design grid

    // Three vertical slices, left to right: Notes, Reminders, Mail. Each slot shows that icon's most
    // recognisable strip (source x as a fraction of the width), then the whole is cut to the shared outline.
    let slices: [(app: String, from: CGFloat)] = [
        ("/System/Applications/Notes.app", 0.0),        // yellow header and dots
        ("/System/Applications/Reminders.app", 0.17),   // the coloured dots and their lines
        ("/System/Applications/Mail.app", 0.667),         // blue edge and the envelope tip
    ]
    // Underlay: the Reminders icon at its natural place fills the paper white wherever a moved strip has
    // its own rounded corner, so no notch shows at the slice joins.
    let under = NSWorkspace.shared.icon(forFile: "/System/Applications/Reminders.app")
    under.size = NSSize(width: px, height: px)
    under.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    for (i, s) in slices.enumerated() {
        let icon = NSWorkspace.shared.icon(forFile: s.app)
        icon.size = NSSize(width: px, height: px)
        var slot = NSRect(x: px * CGFloat(i) / 3, y: 0, width: px / 3, height: px)
        // A moved strip keeps its own rounded rim at top and bottom; take only the band with the dots.
        if s.from > 0, s.from < 0.6 { slot = NSRect(x: slot.minX, y: px * 0.2, width: slot.width, height: px * 0.6) }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: slot).addClip()
        icon.draw(in: NSRect(x: slot.minX - s.from * px, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
    }
    // Keep only what lies inside the icon outline (all three share it), so moved strips get clean edges.
    let mask = NSWorkspace.shared.icon(forFile: notesApp)
    mask.size = NSSize(width: px, height: px)
    mask.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .destinationIn, fraction: 1)

    // The "V" from the Vim logo, without the diamond: grey slab-serif V, heavy black outline, dark 3-D edge.
    // Outline traced in the logo's own coordinates (y down, V spans x 55-425, y 25-375), placed on the left, drawn semi-transparent so the notepad shows through.
    let traced: [(CGFloat, CGFloat)] = [
        (55, 25), (195, 25), (195, 70), (165, 70), (165, 228),   // left serif, left arm's inner edge
        (295, 70), (275, 70), (275, 25), (425, 25), (425, 70),   // right arm's inner edge, right serif
        (395, 70), (160, 375), (90, 375), (90, 70), (55, 70),    // right arm's outer edge, bottom, left arm
    ]
    let w: CGFloat = 200 * s, h = w * 350 / 370
    let origin = NSPoint(x: 146 * s, y: 176 * s)  // bottom left of the Notes slot, clear of the Reminders dots
    func map(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: origin.x + (x - 55) / 370 * w, y: origin.y + (375 - y) / 350 * h)
    }
    func vPath(dx: CGFloat = 0, dy: CGFloat = 0) -> NSBezierPath {
        let p = NSBezierPath()
        for (i, (x, y)) in traced.enumerated() {
            let q = map(x, y)
            if i == 0 { p.move(to: NSPoint(x: q.x + dx, y: q.y + dy)) } else { p.line(to: NSPoint(x: q.x + dx, y: q.y + dy)) }
        }
        p.close()
        p.lineJoinStyle = .miter
        return p
    }
    // Draw the whole V into one transparency layer, so its parts fade together instead of showing through each other.
    let cg = NSGraphicsContext.current!.cgContext
    cg.saveGState()
    cg.setAlpha(vOpacity)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    // Soft drop shadow so the V lifts off the paper.
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -12 * s)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let extrusion = vPath(dx: 9 * s, dy: -9 * s)  // the logo's dark edge, down and to the right
    NSColor.black.setFill()
    extrusion.fill()
    NSGraphicsContext.restoreGraphicsState()
    extrusion.lineWidth = 16 * s
    NSColor.black.setStroke()
    extrusion.stroke()
    let face = vPath()
    NSColor(white: 0.36, alpha: 1).setFill()       // dark grey bevel shows between face and extrusion
    vPath(dx: 4 * s, dy: -4 * s).fill()
    NSColor(white: 0.8, alpha: 1).setFill()        // logo grey #cccccc
    face.fill()
    face.lineWidth = 16 * s
    NSColor.black.setStroke()
    face.stroke()
    // The logo's white highlight along the inner edge of the right arm.
    let shine = NSBezierPath()
    shine.move(to: map(197, 210))
    shine.line(to: map(298, 86))
    shine.lineWidth = 5 * s
    shine.lineCapStyle = .round
    NSColor.white.setStroke()
    shine.stroke()
    cg.endTransparencyLayer()
    cg.restoreGState()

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
