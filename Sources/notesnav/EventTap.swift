import CoreGraphics
import Foundation

/// Key-down event tap. `handler` returns true to swallow the event.
final class KeyTap {
    private var tap: CFMachPort?
    private let handler: (CGEvent) -> Bool

    /// `handler` sees every key-down that NotesNav didn't post itself.
    init(handler: @escaping (CGEvent) -> Bool) { self.handler = handler }

    /// Returns false when the tap cannot be created, which almost always means
    /// the Accessibility permission is missing.
    func start() -> Bool {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: keyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Re-enables the tap when macOS disables it, passes NotesNav's own events through, and asks `handler` about the rest.
    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Log.v("event tap disabled (\(type.rawValue)), re-enabling")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, event.getIntegerValueField(.eventSourceUserData) != synthTag
        else { return Unmanaged.passUnretained(event) }
        return handler(event) ? nil : Unmanaged.passUnretained(event)
    }
}

/// C callback for the tap; forwards to the KeyTap passed as `refcon`.
private func keyTapCallback(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
                            _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
}
