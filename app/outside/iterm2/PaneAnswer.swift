import Foundation

/// What iTerm2 said to one read of a pane, which is one of three things.
///
/// - `found`: iTerm2 answered, and here is the value.
/// - `gone`: iTerm2 answered, and what was asked for is not there: the pane closed, its tab is not selected, or the
///   focus is not in a pane.
/// - `unanswered`: iTerm2 did not answer, or not in time, so nothing is known. iTerm2 is slowest while agents stream.
///
/// A rule that keeps a pane acts on `gone` and keeps what it has on `unanswered`, and asks again at its next look.
public nonisolated enum PaneAnswer<Value> {
    case found(Value)
    case gone
    case unanswered

    /// The value, or nothing for both of the others.
    public var found: Value? {
        if case let .found(value) = self { value } else { nil }
    }

    /// The same answer with the value turned into another.
    public func map<Other>(_ transform: (Value) -> Other) -> PaneAnswer<Other> {
        switch self {
        case let .found(value): .found(transform(value))
        case .gone: .gone
        case .unanswered: .unanswered
        }
    }

    /// The same answer after a step that may find nothing, or get no answer, of its own.
    public func flatMap<Other>(_ step: (Value) -> PaneAnswer<Other>) -> PaneAnswer<Other> {
        switch self {
        case let .found(value): step(value)
        case .gone: .gone
        case .unanswered: .unanswered
        }
    }
}

extension PaneAnswer: Equatable where Value: Equatable {}
extension PaneAnswer: Sendable where Value: Sendable {}
