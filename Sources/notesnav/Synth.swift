import CoreGraphics

/// Marks every event NotesNav posts, so the event tap passes its own events straight through.
let synthTag: Int64 = 0x4E4E_4156  // "NNAV"

/// Virtual key codes NotesNav posts. They are positions on the keyboard, so only layout-independent keys are used.
enum KeyCode {
    static let down: CGKeyCode = 125
    static let up: CGKeyCode = 126
    static let returnKey: CGKeyCode = 36
}

/// Posts keyboard and mouse events to the frontmost app, tagged with `synthTag`.
enum Synth {
    /// Posts a key press. `flags` replaces the event's modifiers, so keys the user
    /// still holds (e.g. Shift from typing "G") don't leak into it.
    static func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: synthTag)
            e.post(tap: .cghidEventTap)
        }
    }

    /// Clicks at a point (CG global coordinates, top-left origin) and puts the pointer back.
    static func click(at p: CGPoint) {
        let saved = CGEvent(source: nil)?.location
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            else { continue }
            e.setIntegerValueField(.eventSourceUserData, value: synthTag)
            e.post(tap: .cghidEventTap)
        }
        if let saved { CGWarpMouseCursorPosition(saved) }
    }
}
