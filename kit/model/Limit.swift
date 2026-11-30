import Foundation

/// One limit of an account at one reading: which limit it is, how much is used, and when it resets.
public struct Limit: Hashable, Sendable {
    public let kind: Kind
    public let used: Percent
    /// Absent when the provider named no reset.
    public let resets: ResetTime?

    public init(kind: Kind, used: Percent, resets: ResetTime?) {
        self.kind = kind
        self.used = used
        self.resets = resets
    }

    /// Which limit: what it counts, and how long it runs. The same kind at two readings is the same
    /// limit, so one label with two periods is two limits, and a reading holds one limit of a kind.
    public struct Kind: Hashable, Sendable {
        public let scope: Scope
        public let period: Period

        public init(scope: Scope, period: Period) {
            self.scope = scope
            self.period = period
        }

        /// A kind the app knows: on every model when the model is absent, on that model otherwise.
        public init(model: String?, period: Period) {
            self.init(scope: model.map(Scope.model) ?? .everyModel, period: period)
        }

        /// A kind the app does not know, under the provider's own label.
        public init(label: String, period: Period) {
            self.init(scope: .labelled(label), period: period)
        }

        /// The account's week, over every model.
        public static let week = Kind(scope: .everyModel, period: .week)

        /// One model's own week, such as Fable's.
        public static func modelWeek(_ model: String) -> Kind {
            Kind(scope: .model(model), period: .week)
        }

        /// Whether this is one model's own week. The Engine gives a verdict to the week and to this.
        public var isModelWeek: Bool {
            switch scope {
            case .model: period == .week
            case .everyModel, .labelled: false
            }
        }

        /// What the words call the limit: the model's name or the provider's label, and none for a
        /// limit on every model. The words say a labelled kind as they say a model's, with the label
        /// in the model's place. Only words read it: what a limit is, is its scope.
        public var name: String? {
            switch scope {
            case .everyModel: nil
            case .model(let name), .labelled(let name): name
            }
        }
    }

    /// What a limit counts.
    public enum Scope: Hashable, Sendable {
        /// Every model: the account's week, its session, or a limit of another length.
        case everyModel
        /// One model, by the name the provider gives it, such as "Fable".
        case model(String)
        /// A kind the app does not know, under the provider's own label. Whatever its period, it is
        /// never the week nor a model's week, and it has no verdict: the account now gives it a row
        /// and nothing else reads it.
        case labelled(String)
    }

    /// How long a limit runs before it resets. A provider can name any length, and the length
    /// is kept as sent.
    public enum Period: Hashable, Sendable {
        case week
        case session
        case other(seconds: Double)
    }
}

extension Limit.Kind {
    /// The limits with one of each kind, each in the place where the first of its kind was sent. Of
    /// two of one kind, the one more used stands, because it is the one that runs out first; of two
    /// used alike, the first. A provider can send one kind twice, as Claude sends a model's week for
    /// each surface, and every reading is made through this, so no reading holds a kind twice.
    static func onePerKind<Each, Used: Comparable>(_ limits: [Each], _ kind: (Each) -> Limit.Kind, _ used: (Each) -> Used) -> [Each] {
        var kept: [Each] = [], place: [Limit.Kind: Int] = [:]
        for limit in limits {
            if let i = place[kind(limit)] {
                if used(limit) > used(kept[i]) { kept[i] = limit }
            } else {
                place[kind(limit)] = kept.count
                kept.append(limit)
            }
        }
        return kept
    }
}
