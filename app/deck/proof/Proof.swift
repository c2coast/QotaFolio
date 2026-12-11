// The proof of the Deck's page: a recording's cards drawn in the page, in a host that no window holds, at a size and a
// look, and the questions of questions.js asked of every card. tools/replay prints one drawing; the kept flow holds
// every recording to its budget.
import AppKit
import CoreGraphics
import DeckHost
import Foundation
import Kit

public enum Proof {
    /// The repository this file is in, read from the source tree: the page in deck/, the recordings, the scripts.
    public static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardizedFileURL
    public static let page = root.appending(path: "deck")
    public static func recording(_ name: String) -> URL { root.appending(path: "recordings/room/\(name)") }
    static let scripts = URL(filePath: #filePath).deletingLastPathComponent()

    /// A script beside this file, as the body that `DeckHost.ask` runs.
    static func script(_ name: String) throws -> String {
        try String(contentsOf: scripts.appending(path: name), encoding: .utf8)
    }

    /// The recording's cards after the post, drawn in the page at the size and the look, with motion reduced, so
    /// each card is final at once, and asked every question. With `first`, only that many of its first cards, for a
    /// count that no recording has. With `picture`, the picture of the page on the stand-in's ground.
    @MainActor
    public static func draw(
        _ recording: Recording, after post: Int, first: Int? = nil, size: CGSize, look: Look, picture: Bool = false
    ) async throws -> Drawn {
        var look = look
        look.lessMotion = true
        let host = DeckHost(folder: page, size: size, look: look)
        try await host.load()
        let all = recording.cards(after: post)
        let cards = First(cards: Array(all.cards.prefix(first ?? all.cards.count)))
        try await host.show(cards)
        let asked: Asked = try await host.ask(try script("questions.js"), ["cards": cards, "reasons": recording.reasons(after: post)])
        let png = picture ? ground(try await host.picture(), look: look) : nil
        return Drawn(questions: asked.questions, cards: asked.cards, refused: try await host.refused(), picture: png)
    }

    /// A picture of the page laid on the stand-in's flat grey of its look: the Deck sits on glass over a terminal,
    /// which a picture with no window cannot draw, and a clear picture shows the cards against nothing.
    static func ground(_ png: Data, look: Look) -> Data? {
        guard let page = NSBitmapImageRep(data: png)?.cgImage else { return nil }
        let dark = look.scheme == .dark
        let grey = Tokens.Surface.standIn(dark: dark, increased: look.moreContrast).parts(dark: dark)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: page.width, height: page.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        context.setFillColor(CGColor(colorSpace: space, components: [grey.red, grey.green, grey.blue, grey.alpha])!)
        context.fill(whole)
        context.draw(page, in: whole)
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// The windows this process has on screen. WebKit makes one of its own for a picture, off screen, so being on
    /// screen is the question, not having a window.
    public static func onScreen() -> [String] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows
            .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() }
            .map { "layer \($0[kCGWindowLayer as String] ?? "?") bounds \($0[kCGWindowBounds as String] ?? "?")" }
    }
}

/// Kit's cards, or the first of them, as the page reads them.
struct First: Encodable {
    let cards: [Card]
}

/// What questions.js answers.
struct Asked: Decodable {
    let questions: [Question]
    let cards: [Answers]
}

/// A question of questions.js. A question that `must` be answered yes decides tools/replay's verdict, and its
/// budget in the kept flow is zero unless budget.json names it.
public struct Question: Decodable, Sendable {
    public let id: String
    public let says: String
    public let must: Bool

    enum CodingKeys: String, CodingKey { case id, says, must }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        says = try c.decode(String.self, forKey: .says)
        must = try c.decodeIfPresent(Bool.self, forKey: .must) ?? false
    }
}

public enum Answer: String, Decodable, Sendable {
    case yes, no
    /// The card has nothing to show for the question, such as a percent with no context.
    case unasked = "-"
}

/// One card's answers, by question id, and why for each "no".
public struct Answers: Decodable, Sendable {
    public let key: String
    public let name: String
    public let state: String
    /// The name as the page drew it, cut or whole. Nil when the page drew no card.
    public let shown: String?
    public let answers: [String: Answer]
    public let why: [String: String]
}

/// One drawing of the page: the questions, every card's answers, and the requests the host refused.
public struct Drawn: Sendable {
    public let questions: [Question]
    public let cards: [Answers]
    public let refused: [Refusal]
    /// The picture, on the stand-in's ground, when one was asked for.
    public let picture: Data?

    /// How many cards answer "no" to each question, the questions with none left out.
    public var noes: [String: Int] {
        var counts: [String: Int] = [:]
        for card in cards {
            for (id, answer) in card.answers where answer == .no { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// Whether every card answers yes to every question that must be, or has nothing to show for it, and the host
    /// refused no request.
    public var passes: Bool {
        refused.isEmpty && cards.allSatisfy { card in questions.allSatisfy { !$0.must || card.answers[$0.id] != .no } }
    }

    /// The answers as a table, one row for each card, and under a card each "no" with why.
    public var table: String {
        let width = min(36, cards.map(\.name.count).max() ?? 0)
        let pad = { (text: String, n: Int) in text.count >= n ? String(text.prefix(n)) : text + String(repeating: " ", count: n - text.count) }
        var lines = [pad("", width + 2) + pad("state", 9) + questions.map { pad($0.id, max(4, $0.id.count) + 1) }.joined()]
        for card in cards {
            lines.append(pad(card.name, width) + "  " + pad(card.state, 9) + questions.map {
                pad(card.answers[$0.id]?.rawValue ?? "?", max(4, $0.id.count) + 1)
            }.joined())
            for question in questions {
                if let why = card.why[question.id] { lines.append("    no \(question.id): \(why)") }
            }
            if let shown = card.shown, shown != card.name { lines.append("    the name is drawn as \"\(shown)\"") }
        }
        lines.append(refused.isEmpty ? "The host refused no request." : "The host refused: " + refused.map(\.description).joined(separator: ", "))
        return lines.joined(separator: "\n")
    }
}
