import Foundation

/// What the app keeps of the places the owner gave the Deck: one place for each kind of reference the Deck is given
/// against, `window` and `pane`. A kind is a way to say where the Deck sits, so a place stays in force when the
/// thing it was given against changes: a window is a different window after iTerm2 restarts, and "where he left it"
/// means the same place in any iTerm2 window. A place against a pane is the offset from the pane's bottom centre,
/// and a Deck whose pane is not known keeps the place it has against its window. A kind this build does not know,
/// such as `room`, is kept and written back as it was found, so a later build and this one share the one value
/// without a migration.
///
/// It is one value for the app's preferences, under `key`: JSON with sorted keys, so the same memory is always the
/// same bytes, `{"places":{"window":{"dx":50,"dy":20,"height":120,"width":400}}}`. A kind with no place is at home.
public nonisolated struct DeckMemory: Equatable, Sendable {
    /// The preferences key. A change of shape that this build and an earlier build cannot share is a new key.
    public static let key = "deck.places.v1"

    /// The kinds of reference this build knows.
    public enum Reference: String, Sendable, CaseIterable, Hashable {
        case window
        case pane
    }

    private var places: [Reference: Place] = [:]
    /// Each kind this build does not know, and each entry of a kind it knows that it cannot read, as it was found.
    private var kept: [String: JSONValue] = [:]

    public init() {}

    /// The memory in a stored value. No value, and a value that is not a memory, are an empty memory: the Deck is
    /// at home.
    public init(stored: Data?) {
        guard let stored, let wire = try? JSONDecoder().decode(Wire.self, from: stored) else { return }
        for (name, value) in wire.places {
            if let reference = Reference(rawValue: name), let place = value.place {
                places[reference] = place
            } else {
                kept[name] = value
            }
        }
    }

    /// The value to store.
    public var stored: Data {
        var entries = kept
        for (reference, place) in places { entries[reference.rawValue] = JSONValue(place) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(Wire(places: entries))) ?? Data()
    }

    /// The place given against a kind of reference, or nil when the Deck is at home against it. Setting nil goes home.
    public subscript(_ reference: Reference) -> Place? {
        get { places[reference] }
        set {
            places[reference] = newValue
            kept[reference.rawValue] = nil
        }
    }

    private struct Wire: Codable {
        let places: [String: JSONValue]
    }
}

private nonisolated extension JSONValue {
    init(_ place: Place) {
        self = .object(["dx": .number(place.dx), "dy": .number(place.dy), "width": .number(place.width), "height": .number(place.height)])
    }

    /// The place this value holds, or nil when it holds anything else.
    var place: Place? {
        guard case let .object(fields) = self,
              case let .number(dx)? = fields["dx"], case let .number(dy)? = fields["dy"],
              case let .number(width)? = fields["width"], case let .number(height)? = fields["height"]
        else { return nil }
        return Place(dx: dx, dy: dy, width: width, height: height)
    }
}
