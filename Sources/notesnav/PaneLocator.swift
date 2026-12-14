import ApplicationServices

/// The three panes of Notes' main window. Each value is the pane's content element
/// (AXOutline / AXTable / AXTextArea), not its scroll area. See docs/ax-notes.md.
struct Panes {
    /// The split group holding the panes; walking up from a focused element stops here.
    let splitGroup: AXUIElement
    /// Each pane's content element: AXOutline, AXTable (or gallery AXList) and AXTextArea.
    var elements: [Pane: AXUIElement] = [:]
    /// Each pane's scroll area, whose frame is the visible part of the pane.
    var scrollAreas: [Pane: AXUIElement] = [:]

    /// Reads only the split group's direct children and one level below, never rows:
    /// the note list can hold thousands of rows.
    static func locate(app: AXUIElement) -> Panes? {
        guard let win = AX.element(app, kAXFocusedWindowAttribute),
              let split = AX.children(win).first(where: { AX.role($0) == kAXSplitGroupRole })
        else { return nil }
        var p = Panes(splitGroup: split)
        for area in AX.children(split) where AX.role(area) == kAXScrollAreaRole {
            for c in AX.children(area) {
                let pane: Pane? = switch AX.role(c) {
                case kAXOutlineRole: .sidebar
                case kAXTableRole: .list
                // Gallery view (e.g. the Quick Notes folder): the note list is a collection, and there is no editor.
                case kAXListRole where AX.string(c, kAXSubroleAttribute) == "AXCollectionList": .list
                case kAXTextAreaRole: .editor
                default: nil
                }
                if let pane { p.elements[pane] = c; p.scrollAreas[pane] = area }
            }
        }
        // A window without the note list (e.g. a note in its own window) is not the main window.
        return p.elements[.list] == nil ? nil : p
    }

    /// The pane containing `el`, walking up AXParent until the split group.
    func pane(containing el: AXUIElement) -> (pane: Pane, isPaneElement: Bool)? {
        var cur: AXUIElement? = el
        var depth = 0
        while let c = cur, depth < 40 {
            if CFEqual(c, splitGroup) { return nil }
            if let hit = elements.first(where: { CFEqual($0.value, c) }) { return (hit.key, depth == 0) }
            cur = AX.parent(c)
            depth += 1
        }
        return nil
    }
}
