import ApplicationServices
import CoreGraphics
import Foundation
import ITerm2

/// The reads of one element of an app's accessibility tree: an attribute, a frame, the bounds of one character and
/// the three questions about where a row starts. Every call is a read. The one setter here is the messaging
/// timeout, which keeps a busy app from stalling the reader. Each read answers as a `PaneAnswer`: the value, that
/// iTerm2 has nothing there, or that it gave no answer.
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

    /// What a failed call says. iTerm2 answered that there is nothing when the element is invalid, which is an
    /// element that its tree dropped, or when it has no value for the attribute, or does not have the attribute. The
    /// system answers that there is nothing when the person took the permission away, `apiDisabled`. Every other
    /// failure is no answer: `cannotComplete`, which is what a call that waited out the timeout gets, `failure`,
    /// `notImplemented`, `illegalArgument`, which is a parameter that the text left behind between two calls, and the
    /// rest.
    private static func answer(_ status: AXError, _ out: CFTypeRef?) -> PaneAnswer<CFTypeRef> {
        switch status {
        case .success:
            out.map { .found($0) } ?? .gone
        case .invalidUIElement, .noValue, .attributeUnsupported, .parameterizedAttributeUnsupported, .apiDisabled:
            .gone
        default:
            .unanswered
        }
    }

    func value(_ attribute: String) -> PaneAnswer<CFTypeRef> {
        var out: CFTypeRef?
        return Self.answer(AXUIElementCopyAttributeValue(raw, attribute as CFString, &out), out)
    }

    func element(_ attribute: String) -> PaneAnswer<Element> {
        value(attribute).flatMap { out in
            CFGetTypeID(out) == AXUIElementGetTypeID() ? .found(Element(unsafeDowncast(out as AnyObject, to: AXUIElement.self))) : .gone
        }
    }

    /// The elements of an attribute, none when there are none or iTerm2 gave no answer.
    func elements(_ attribute: String) -> [Element] {
        guard let out = value(attribute).found as? [AnyObject] else { return [] }
        return out.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { Element(unsafeDowncast($0 as AnyObject, to: AXUIElement.self)) }
    }

    var role: PaneAnswer<String> { value(kAXRoleAttribute).flatMap { ($0 as? String).map { .found($0) } ?? .gone } }

    /// The element's frame, in the space of the system's window list: points, the origin at the top left of the
    /// primary screen, y growing down.
    var frame: PaneAnswer<CGRect> {
        value(kAXPositionAttribute).flatMap { position in
            value(kAXSizeAttribute).flatMap { size in
                guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return .gone }
                var origin = CGPoint.zero, extent = CGSize.zero
                guard AXValueGetValue(unsafeDowncast(position as AnyObject, to: AXValue.self), .cgPoint, &origin),
                      AXValueGetValue(unsafeDowncast(size as AnyObject, to: AXValue.self), .cgSize, &extent) else { return .gone }
                return .found(CGRect(origin: origin, size: extent))
            }
        }
    }

    /// The text of a text area: all that iTerm2 exposes of its buffer.
    var text: PaneAnswer<String> { value(kAXValueAttribute).flatMap { ($0 as? String).map { .found($0) } ?? .gone } }

    private func ask(_ attribute: String, _ parameter: CFTypeRef) -> PaneAnswer<CFTypeRef> {
        var out: CFTypeRef?
        return Self.answer(AXUIElementCopyParameterizedAttributeValue(raw, attribute as CFString, parameter, &out), out)
    }

    /// Where the character at a UTF-16 offset of the text is drawn.
    func bounds(ofCharacterAt offset: Int) -> PaneAnswer<CGRect> {
        var range = CFRange(location: offset, length: 1)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return .gone }
        return ask(kAXBoundsForRangeParameterizedAttribute, parameter).flatMap { out in
            var rect = CGRect.zero
            guard CFGetTypeID(out) == AXValueGetTypeID(),
                  AXValueGetValue(unsafeDowncast(out as AnyObject, to: AXValue.self), .cgRect, &rect) else { return .gone }
            return .found(rect)
        }
    }

    /// The UTF-16 offset in the text of the character drawn at a point of the screen.
    func offset(atPoint point: CGPoint) -> PaneAnswer<Int> {
        var point = point
        guard let parameter = AXValueCreate(.cgPoint, &point) else { return .gone }
        return ask(kAXRangeForPositionParameterizedAttribute, parameter).flatMap { range(of: $0).map { .found($0.location) } ?? .gone }
    }

    /// The row, counted from the first row of what iTerm2 exposes, that holds a UTF-16 offset of the text.
    func row(containing offset: Int) -> PaneAnswer<Int> {
        ask(kAXLineForIndexParameterizedAttribute, offset as CFNumber).flatMap { ($0 as? Int).map { .found($0) } ?? .gone }
    }

    /// The UTF-16 offset in the text where a row starts. A row that wraps counts as the rows it is drawn in.
    func start(ofRow row: Int) -> PaneAnswer<Int> {
        ask(kAXRangeForLineParameterizedAttribute, row as CFNumber).flatMap { range(of: $0).map { .found($0.location) } ?? .gone }
    }

    private func range(of value: CFTypeRef) -> CFRange? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(unsafeDowncast(value as AnyObject, to: AXValue.self), .cfRange, &range) && range.location != kCFNotFound ? range : nil
    }
}

/// Why a chain of reads ended before its last: iTerm2 said there is nothing, or did not answer. `get()` throws it, so
/// that a read of many steps ends at its first miss.
enum PaneMiss: Error {
    case gone
    case unanswered
}

extension PaneAnswer {
    func get() throws -> Value {
        switch self {
        case let .found(value): value
        case .gone: throw PaneMiss.gone
        case .unanswered: throw PaneMiss.unanswered
        }
    }
}
