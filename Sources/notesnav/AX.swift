import ApplicationServices
import AppKit

/// Thin helpers over the Accessibility C API. Reads return nil on any error, so callers treat
/// a slow or unresponsive Notes as "nothing there" and pass keys through.
enum AX {
    /// The running app's element, with a messaging timeout so a stalled app can't block NotesNav. Nil if it isn't running.
    static func appElement(bundleID: String, timeout: Float = 0.25) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        else { return nil }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, timeout)
        return el
    }

    /// Reads an attribute. Logs unexpected AX errors (not "no value" / "unsupported") in verbose mode.
    static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, name as CFString, &v)
        if err != .success && err != .noValue && err != .attributeUnsupported {
            Log.v("AX error \(err.rawValue) reading \(name)")
        }
        return err == .success ? v : nil
    }

    /// Reads a string attribute.
    static func string(_ el: AXUIElement, _ name: String) -> String? { attr(el, name) as? String }
    /// Reads a boolean attribute.
    static func bool(_ el: AXUIElement, _ name: String) -> Bool? { (attr(el, name) as? NSNumber)?.boolValue }
    /// The element's AXRole, for example AXTable.
    static func role(_ el: AXUIElement) -> String? { string(el, kAXRoleAttribute) }
    /// The element's direct children; empty on error.
    static func children(_ el: AXUIElement) -> [AXUIElement] { (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
    /// The element's AXParent.
    static func parent(_ el: AXUIElement) -> AXUIElement? {
        element(el, kAXParentAttribute)
    }

    /// Reads an attribute that holds another element, such as AXFocusedUIElement. Checks the type before casting.
    static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attr(el, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    @discardableResult
    /// Sets an attribute. Returns false and logs on failure.
    static func set(_ el: AXUIElement, _ name: String, _ value: CFTypeRef) -> Bool {
        let err = AXUIElementSetAttributeValue(el, name as CFString, value)
        if err != .success { Log.v("AX error \(err.rawValue) setting \(name)") }
        return err == .success
    }

    /// The first descendant with this role, searching breadth-first up to `depth` levels down.
    static func descendant(_ el: AXUIElement, role: String, depth: Int) -> AXUIElement? {
        var level = [el]
        for _ in 0..<depth {
            level = level.flatMap(children)
            if let hit = level.first(where: { AX.role($0) == role }) { return hit }
        }
        return nil
    }

    /// The nearest ancestor (or `el` itself) with this role, up to `depth` levels up.
    static func ancestor(_ el: AXUIElement, role: String, depth: Int) -> AXUIElement? {
        var cur: AXUIElement? = el
        for _ in 0...depth {
            guard let c = cur else { return nil }
            if AX.role(c) == role { return c }
            cur = parent(c)
        }
        return nil
    }

    /// Position and size in AX coordinates: global, top-left origin of the primary screen.
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = attr(el, kAXPositionAttribute), let s = attr(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }
}
