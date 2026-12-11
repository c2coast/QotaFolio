import ApplicationServices
import CoreGraphics
import Foundation
import ITerm2

/// The reads of one element of an app's accessibility tree: an attribute, a frame, the bounds of one character and
/// the three questions about where a row starts. Every call is a read. The one setter here is the messaging
/// timeout, which keeps a busy app from stalling the reader.
nonisolated struct Element {
    /// How long a call waits on iTerm2 before it gives up, in seconds.
    static let timeout: Float = 0.25

    let raw: AXUIElement

    /// The element of an application's process.
    init(processID: pid_t) {
        self.init(AXUIElementCreateApplication(processID))
    }

    init(_ raw: AXUIElement) {
        self.raw = raw
        AXUIElementSetMessagingTimeout(raw, Self.timeout)
    }

    /// The element a handle names, or nothing when the handle holds some other object.
    init?(_ handle: PaneHandle) {
        guard CFGetTypeID(handle.object) == AXUIElementGetTypeID() else { return nil }
        self.init(unsafeDowncast(handle.object as AnyObject, to: AXUIElement.self))
    }

    var handle: PaneHandle { PaneHandle(raw) }

    func value(_ attribute: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(raw, attribute as CFString, &out) == .success ? out : nil
    }

    func element(_ attribute: String) -> Element? {
        guard let out = value(attribute), CFGetTypeID(out) == AXUIElementGetTypeID() else { return nil }
        return Element(unsafeDowncast(out as AnyObject, to: AXUIElement.self))
    }

    func elements(_ attribute: String) -> [Element] {
        guard let out = value(attribute) as? [AnyObject] else { return [] }
        return out.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { Element(unsafeDowncast($0 as AnyObject, to: AXUIElement.self)) }
    }

    var role: String? { value(kAXRoleAttribute) as? String }

    /// The element's frame, in the space of the system's window list: points, the origin at the top left of the
    /// primary screen, y growing down.
    var frame: CGRect? {
        guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(position as AnyObject, to: AXValue.self), .cgPoint, &origin),
              AXValueGetValue(unsafeDowncast(size as AnyObject, to: AXValue.self), .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// The text of a text area: all that iTerm2 exposes of its buffer.
    var text: String? { value(kAXValueAttribute) as? String }

    private func ask(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var out: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(raw, attribute as CFString, parameter, &out)
        return status == .success ? out : nil
    }

    /// Where the character at a UTF-16 offset of the text is drawn.
    func bounds(ofCharacterAt offset: Int) -> CGRect? {
        var range = CFRange(location: offset, length: 1)
        guard let parameter = AXValueCreate(.cfRange, &range), let out = ask(kAXBoundsForRangeParameterizedAttribute, parameter),
              CFGetTypeID(out) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(unsafeDowncast(out as AnyObject, to: AXValue.self), .cgRect, &rect) else { return nil }
        return rect
    }

    /// The UTF-16 offset in the text of the character drawn at a point of the screen.
    func offset(atPoint point: CGPoint) -> Int? {
        var point = point
        guard let parameter = AXValueCreate(.cgPoint, &point), let out = ask(kAXRangeForPositionParameterizedAttribute, parameter),
              let range = range(of: out) else { return nil }
        return range.location
    }

    /// The row, counted from the first row of what iTerm2 exposes, that holds a UTF-16 offset of the text.
    func row(containing offset: Int) -> Int? {
        ask(kAXLineForIndexParameterizedAttribute, offset as CFNumber) as? Int
    }

    /// The UTF-16 offset in the text where a row starts. A row that wraps counts as the rows it is drawn in.
    func start(ofRow row: Int) -> Int? {
        ask(kAXRangeForLineParameterizedAttribute, row as CFNumber).flatMap(range(of:))?.location
    }

    private func range(of value: CFTypeRef) -> CFRange? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(unsafeDowncast(value as AnyObject, to: AXValue.self), .cfRange, &range) && range.location != kCFNotFound ? range : nil
    }
}
