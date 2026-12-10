// The values the Deck's host takes and gives: the look it draws the page in, a request it refused, and the
// errors its calls throw.
import Foundation

/// How the page is drawn: the Mac's light or dark appearance, and the three accessibility settings that the
/// page reads as attributes on its root. The app reads them from the Mac; a test or a tool names them.
public struct Look: Equatable, Sendable {
    public enum Scheme: Sendable {
        case light, dark
    }

    public var scheme: Scheme
    public var moreContrast: Bool
    public var lessMotion: Bool
    public var lessTransparency: Bool

    public init(_ scheme: Scheme = .light, moreContrast: Bool = false, lessMotion: Bool = false, lessTransparency: Bool = false) {
        self.scheme = scheme
        self.moreContrast = moreContrast
        self.lessMotion = lessMotion
        self.lessTransparency = lessTransparency
    }

    /// The attributes on the page's root, each with its value when the setting is on. The page's stylesheet
    /// answers these and not the media features, because a test cannot turn a media feature on for one web view,
    /// and with attributes the test and the screen run one path.
    var attributes: [(name: String, value: String?)] {
        [
            ("data-contrast", moreContrast ? "more" : nil),
            ("data-motion", lessMotion ? "reduce" : nil),
            ("data-transparency", lessTransparency ? "reduce" : nil),
        ]
    }

    /// A script that sets the attributes on the root. Its text is made of the constants above, never of a value
    /// the page gave.
    var script: String {
        let pairs = attributes.map { "[\"\($0.name)\", \($0.value.map { "\"\($0)\"" } ?? "null")]" }
        return """
            for (const [name, value] of [\(pairs.joined(separator: ", "))]) {
              if (value === null) document.documentElement.removeAttribute(name);
              else document.documentElement.setAttribute(name, value);
            }
            """
    }
}

/// A request the host did not let through, by what it was and the address it named.
public struct Refusal: Equatable, Sendable, CustomStringConvertible {
    public enum Kind: String, Sendable {
        /// A file the page asked for that its folder does not hold.
        case missing
        /// A file outside the page's folder, by a path that leaves it or a link that points out of it.
        case outside
        /// A navigation that leaves the scheme `deck:`.
        case navigation
        /// A new window the page tried to open.
        case window
        /// A request the page's policy header blocked in the page, such as a `fetch` of an `https` address.
        case policy
    }

    public let kind: Kind
    public let address: String

    public init(_ kind: Kind, _ address: String) {
        self.kind = kind
        self.address = address
    }

    public var description: String { "\(kind.rawValue) \(address)" }
}

/// Why a call of the host did not end as it says.
public enum DeckHostError: Error, Equatable, CustomStringConvertible {
    /// A call that reads or changes the page came before `load()` ended.
    case notLoaded
    /// The navigation to the page's entry failed, with WebKit's reason.
    case loadFailed(String)
    /// The entry module ran, but it exports no function `show`.
    case noShow
    /// A script threw, with the page's message.
    case script(String)
    /// The page did not answer within the host's patience. A load whose every file is local ends in well under a
    /// second, so this is a page that waits on something that never comes, not a slow one.
    case noAnswer(String, after: Duration)
    /// The page's web content process ended.
    case pageEnded
    /// The snapshot did not come back at two pixels to the point.
    case picture(String)

    public var description: String {
        switch self {
        case .notLoaded: "The page is not loaded. Call load() first."
        case .loadFailed(let reason): "The page did not load: \(reason)"
        case .noShow: "The entry module \(DeckHost.module) exports no function show."
        case .script(let message): "A script threw: \(message)"
        case .noAnswer(let what, let after): "The page did not answer \(what) within \(after)."
        case .pageEnded: "The page's web content process ended."
        case .picture(let reason): "The picture failed: \(reason)"
        }
    }
}
