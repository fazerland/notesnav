import AppKit
import ApplicationServices

/// Vimium-style hint labels over the visible folders and notes (or lists and reminders). Picking one clicks
/// the row, because setting AXSelectedRows does not make the app load the item (docs/ax-notes.md).
struct HintTarget {
    let pane: Pane
    /// The row or button the label stands for. The click point is read from it at pick time, not stored:
    /// the list may have scrolled since the labels were drawn.
    let element: AXUIElement
    /// Click the left margin instead of the centre (AppProfile.hintClickAtLeft).
    let atLeft: Bool
    let label: CGPoint   // top-left of the label, AX coordinates

    /// The element's frame as it is now, clipped to its pane (`area`, AX coordinates); nil when it is out of view.
    func visibleFrame(in area: CGRect) -> CGRect? {
        guard let v = AX.frame(element)?.intersection(area), !v.isNull, v.height >= 10 else { return nil }
        return v
    }

    /// Where to click now (AX coordinates), or nil when the element has left the visible pane.
    func clickPoint(in area: CGRect) -> CGPoint? {
        visibleFrame(in: area).map { CGPoint(x: atLeft ? $0.minX + 6 : $0.midX, y: $0.midY) }
    }
}

/// Vimium's default hint characters, home row first.
let hintChars = Array("sadfjklewcmpgh")

/// Prefix-free labels: single letters when they suffice, otherwise all two-letter labels. Pure.
func hintLabels(count: Int, chars: [Character] = hintChars) -> [String] {
    if count <= chars.count { return chars.prefix(count).map(String.init) }
    let pairs = chars.flatMap { a in chars.map { b in String([a, b]) } }
    return Array(pairs.prefix(count))  // shortcut: chars² max (196); more visible rows than that get no label
}

/// Visible rows of the sidebar and the list, clipped to their scroll areas. Reads AXVisibleRows only,
/// never all rows. With `sidebarHasButtonGrid`, a sidebar row holding a grid of buttons (Reminders'
/// smart lists) gets one label per button.
func hintTargets(panes: Panes, profile: AppProfile) -> [HintTarget] {
    var out: [HintTarget] = []
    for pane in [Pane.sidebar, .list] {
        guard let el = panes.elements[pane], let area = panes.scrollAreas[pane].flatMap(AX.frame),
              let rows = AX.attr(el, kAXVisibleRowsAttribute) as? [AXUIElement] else { continue }
        for row in rows {
            if pane == .sidebar, profile.sidebarHasButtonGrid, let grid = AX.descendant(row, role: "AXGrid", depth: 3) {
                for b in AX.children(grid) where AX.role(b) == kAXButtonRole {
                    let t = HintTarget(pane: pane, element: b, atLeft: false, label: .zero)
                    guard let f = t.visibleFrame(in: area) else { continue }
                    out.append(HintTarget(pane: pane, element: b, atLeft: false, label: CGPoint(x: f.minX + 4, y: f.minY + 4)))
                }
                continue
            }
            let t = HintTarget(pane: pane, element: row, atLeft: profile.hintClickAtLeft, label: .zero)
            guard let v = t.visibleFrame(in: area) else { continue }
            out.append(HintTarget(pane: pane, element: row, atLeft: t.atLeft, label: CGPoint(x: v.minX + 6, y: v.midY - 9)))
        }
    }
    return out
}

/// Click-through panel showing the labels. Covers the split group (all three panes).
final class HintOverlay {
    private let panel: NSPanel
    private let view = HintView()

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

    /// `area` and label points are AX coordinates.
    func show(area: CGRect, labels: [(String, CGPoint)], typed: String) {
        guard let primary = NSScreen.screens.first else { return }
        panel.setFrame(NSRect(x: area.minX, y: primary.frame.height - area.maxY, width: area.width, height: area.height),
                       display: false)
        // Convert to view coordinates: origin bottom-left of the panel.
        view.labels = labels.map { ($0.0, CGPoint(x: $0.1.x - area.minX, y: area.maxY - $0.1.y)) }
        view.typed = typed
        view.needsDisplay = true
        panel.orderFrontRegardless()
    }

    /// Removes the labels from the screen.
    func hide() { panel.orderOut(nil) }
}

/// Draws the yellow labels; the typed prefix is greyed out and non-matching labels are hidden.
private final class HintView: NSView {
    var labels: [(String, CGPoint)] = []  // point = top-left of the label in view coordinates
    var typed = ""

    /// Draws every label that still matches `typed`.
    override func draw(_ dirty: NSRect) {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
        for (label, topLeft) in labels where label.hasPrefix(typed) {
            let rest = NSMutableAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.black])
            rest.addAttribute(.foregroundColor, value: NSColor.black.withAlphaComponent(0.35),
                              range: NSRange(location: 0, length: typed.count))
            let size = rest.size()
            let box = NSRect(x: topLeft.x, y: topLeft.y - size.height - 3, width: size.width + 8, height: size.height + 3)
            NSColor(calibratedRed: 1, green: 0.85, blue: 0.25, alpha: 1).setFill()
            let path = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            path.fill()
            NSColor.black.withAlphaComponent(0.4).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            rest.draw(at: NSPoint(x: box.minX + 4, y: box.minY + 1.5))
        }
    }
}

/// Result of one key in hint mode.
enum HintStep: Equatable {
    case cancel
    case narrow(String)  // new typed prefix
    case pick(Int)       // index into labels
}

/// One key while hints are shown. Pure. Esc or a key that matches no label cancels; Delete undoes a letter.
func hintStep(labels: [String], typed: String, char: String, chars: [Character] = hintChars) -> HintStep {
    if char == "\u{7f}" { return typed.isEmpty ? .cancel : .narrow(String(typed.dropLast())) }
    let c = char.lowercased()
    guard c.count == 1, let ch = c.first, chars.contains(ch) else { return .cancel }
    let t = typed + c
    if let i = labels.firstIndex(of: t) { return .pick(i) }
    return labels.contains { $0.hasPrefix(t) } ? .narrow(t) : .cancel
}
