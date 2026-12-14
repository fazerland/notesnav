import ApplicationServices
import AppKit

/// Bundle identifier of Apple Notes; NotesNav only acts while this app is frontmost.
let notesBundleID = "com.apple.Notes"

/// Thin helpers over the Accessibility C API. Reads return nil on any error, so callers treat
/// a slow or unresponsive Notes as "nothing there" and pass keys through.
enum AX {
    /// The Notes application element, with a messaging timeout so a stalled Notes can't block NotesNav. Nil if Notes isn't running.
    static func notesApp(timeout: Float = 0.25) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: notesBundleID).first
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
        guard let p = attr(el, kAXParentAttribute) else { return nil }
        return (p as! AXUIElement)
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

    /// Position and size in AX coordinates: global, top-left origin of the primary screen.
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = attr(el, kAXPositionAttribute), let s = attr(el, kAXSizeAttribute) else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }
}
