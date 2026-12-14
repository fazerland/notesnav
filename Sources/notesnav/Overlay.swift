import AppKit

/// Click-through, non-activating panel that outlines the focused pane and shows a NAV badge while navigating.
final class Overlay {
    private let panel: NSPanel
    private let view = OverlayView()

    /// Builds the click-through panel; it is shown on demand.
    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = view
    }

    /// `axFrame` uses Accessibility coordinates: global, top-left origin of the primary screen.
    func show(axFrame: CGRect, badge: Bool) {
        guard let primary = NSScreen.screens.first else { return }
        let frame = NSRect(x: axFrame.minX, y: primary.frame.height - axFrame.maxY,
                           width: axFrame.width, height: axFrame.height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if view.badge != badge { view.badge = badge }
        view.needsDisplay = true
        panel.orderFrontRegardless()
    }

    /// Removes the border from the screen.
    func hide() { panel.orderOut(nil) }
}

/// Draws the accent-coloured border and, when `badge` is set, the NAV badge.
private final class OverlayView: NSView {
    var badge = false

    /// Draws the border around the whole view and the badge in its top-right corner.
    override func draw(_ dirty: NSRect) {
        let accent = NSColor.controlAccentColor
        accent.setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        border.lineWidth = 2
        border.stroke()

        guard badge else { return }
        let text = NSAttributedString(string: "NAV", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
            .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        let box = NSRect(x: bounds.maxX - size.width - 18, y: bounds.maxY - size.height - 12,
                         width: size.width + 10, height: size.height + 4)
        accent.setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        text.draw(at: NSPoint(x: box.minX + 5, y: box.minY + 2))
    }
}
