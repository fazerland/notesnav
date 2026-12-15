import ApplicationServices

/// The panes of a supported app's main window. Each value is the pane's content element
/// (AXOutline / AXTable / AXTextArea), not its scroll area. See docs/ax-notes.md.
struct Panes {
    /// The split group holding the panes; walking up from a focused element stops here.
    let splitGroup: AXUIElement
    /// Each pane's content element, as the profile classified it.
    var elements: [Pane: AXUIElement] = [:]
    /// Each pane's scroll area, whose frame is the visible part of the pane.
    var scrollAreas: [Pane: AXUIElement] = [:]

    /// Finds the panes in the focused window. Reads only the split group's children, scroll areas
    /// (directly or inside an AXLayoutArea, as in Reminders) and their direct content, never rows:
    /// a list can hold thousands of rows. Nil when the focused window has no list pane, for example
    /// a note opened in its own window.
    static func locate(app: AXUIElement, profile: AppProfile) -> Panes? {
        guard let win = AX.element(app, kAXFocusedWindowAttribute),
              let split = AX.children(win).first(where: { AX.role($0) == kAXSplitGroupRole })
        else { return nil }
        var p = Panes(splitGroup: split)
        for child in AX.children(split) {
            let areas: [(AXUIElement, Bool)] = switch AX.role(child) {
            case kAXScrollAreaRole: [(child, false)]
            case "AXLayoutArea": AX.children(child).filter { AX.role($0) == kAXScrollAreaRole }.map { ($0, true) }
            default: []
            }
            for (area, inLayoutArea) in areas {
                for c in AX.children(area) {
                    let role = AX.role(c)
                    let subrole = role == kAXListRole ? AX.string(c, kAXSubroleAttribute) : nil
                    if let pane = profile.classify(role, subrole, inLayoutArea) {
                        p.elements[pane] = c
                        p.scrollAreas[pane] = area
                    }
                }
            }
        }
        return p.elements[.list] == nil ? nil : p
    }

    /// The pane containing `el`, walking up AXParent until the split group.
    func pane(containing el: AXUIElement) -> Pane? {
        var cur: AXUIElement? = el
        var depth = 0
        while let c = cur, depth < 40 {
            if CFEqual(c, splitGroup) { return nil }
            if let hit = elements.first(where: { CFEqual($0.value, c) }) { return hit.key }
            cur = AX.parent(c)
            depth += 1
        }
        return nil
    }
}
