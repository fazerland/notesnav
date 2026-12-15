import ApplicationServices
import AppKit

// Prints structure only: role, subrole, identifier, frame, focused. Never titles or values.
func axdump(depth: Int, profile: AppProfile) -> Int32 {
    guard AXIsProcessTrusted() else {
        FileHandle.standardError.write(Data("Not trusted. Grant Accessibility to this terminal app in System Settings → Privacy & Security → Accessibility, then re-run.\n".utf8))
        return 2
    }
    guard let app = AX.appElement(bundleID: profile.bundleID, timeout: 2) else {
        FileHandle.standardError.write(Data("\(profile.name) is not running.\n".utf8))
        return 1
    }
    if let f = AX.attr(app, kAXFocusedUIElementAttribute) {
        print("# focused element: \(describe(f as! AXUIElement))")
    }
    for w in AX.children(app) { walk(w, 0, depth) }
    return 0
}

/// One line per element: role, subrole, identifier, frame, focus.
private func describe(_ el: AXUIElement) -> String {
    var parts = [AX.role(el) ?? "?"]
    if let s = AX.string(el, kAXSubroleAttribute) { parts.append("subrole=\(s)") }
    // Reminders names its layout area after the list, so that identifier is user content.
    if let i = AX.string(el, kAXIdentifierAttribute) { parts.append(AX.role(el) == "AXLayoutArea" ? "id=<redacted>" : "id=\(i)") }
    if let f = AX.frame(el) { parts.append("frame=(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)))") }
    if AX.bool(el, kAXFocusedAttribute) == true { parts.append("FOCUSED") }
    return parts.joined(separator: " ")
}

/// Prints `el` and its descendants down to `max` levels, indented by depth.
private func walk(_ el: AXUIElement, _ level: Int, _ max: Int) {
    print(String(repeating: "  ", count: level) + describe(el))
    guard level < max else { return }
    for c in AX.children(el) { walk(c, level + 1, max) }
}
