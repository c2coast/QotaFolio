// A recording of the Room, `recordings/room/<name>/posts.jsonl`, played through Kit: the cards of the poster's room
// after any of its posts, the post to draw, and each failed agent's reason in the recording's own words.
import Foundation
import Kit

public struct Recording: Sendable {
    /// One post as the hub took it: `{"at": <ms>, "pid": <the poster's process>, "body": <the post>}`.
    struct Post: Decodable, Sendable {
        var at: Int64
        var pid: Int32
        var body: SessionPost
    }

    /// The folder's last name, such as `cards-5`.
    public let name: String
    public var count: Int { posts.count }
    private let posts: [Post]
    /// Each line of posts.jsonl as it is, for what the recording itself says, apart from Kit's reading of it.
    private let lines: [Data]

    public init(folder: URL) throws {
        name = folder.lastPathComponent
        let file = folder.appending(path: "posts.jsonl")
        let text = try String(contentsOf: file, encoding: .utf8)
        lines = text.split(separator: "\n").map { Data($0.utf8) }
        posts = try lines.enumerated().map { index, line in
            do {
                return try JSONDecoder().decode(Post.self, from: line)
            } catch {
                throw RecordingError("posts.jsonl:\(index + 1) does not decode: \(error)")
            }
        }
        guard !posts.isEmpty else { throw RecordingError("\(file.path) holds no post.") }
    }

    /// The cards of the poster's room after the nth post, from 1, at the time of that post.
    public func cards(after n: Int) -> Cards {
        let (room, asker, at) = room(after: n)
        return room.cards(for: asker, at: at)
    }

    /// The Room after the nth post, from 1, with the poster that asks for its cards and the time of that post.
    public func room(after n: Int) -> (room: Room, asker: [Int32], at: Int64) {
        var room = Room()
        for post in posts[..<n] { _ = room.take(post.body, from: post.pid, at: post.at) }
        return (room, [posts[n - 1].pid], posts[n - 1].at)
    }

    /// The post a moment names, from 1.
    public func post(_ moment: Moment) throws -> Int {
        switch moment {
        case .number(let n):
            guard (1...posts.count).contains(n) else { throw RecordingError("the recording holds \(posts.count) posts, so post \(n) is not in it.") }
            return n
        case .last:
            return posts.count
        case .busy, .failed:
            // The latest post with the most cards at work. For `failed`, only a post where a card has failed with its
            // reason.
            var best: (post: Int, working: Int)?
            var room = Room()
            for (index, post) in posts.enumerated() {
                _ = room.take(post.body, from: post.pid, at: post.at)
                let cards = room.cards(for: [post.pid], at: post.at).cards
                if moment == .failed, !cards.contains(where: { if case .failed(let reason?) = $0.state { !reason.isEmpty } else { false } }) { continue }
                let working = cards.filter { $0.state == .working }.count
                if working > 0, working >= best?.working ?? 0 { best = (index + 1, working) }
            }
            guard let best else { throw RecordingError("no post of \(name) has \(moment == .failed ? "a failed card with its reason and a card at work" : "a card at work").") }
            return best.post
        }
    }

    /// Each agent that has failed after the nth post, by its card's key, `<session id>/<agent id>`, with the reason
    /// its post gave, read from the post itself and not through Kit. An agent that failed with no reason is absent.
    public func reasons(after n: Int) -> [String: String] {
        struct Raw: Decodable {
            struct Body: Decodable {
                struct Session: Decodable { var id: String }
                struct Agent: Decodable { var id: String; var status: String?; var failure: String? }
                var session: Session
                var agents: [Agent]
            }
            var body: Body
        }
        var reasons: [String: String] = [:]
        for line in lines[..<n] {
            guard let raw = try? JSONDecoder().decode(Raw.self, from: line) else { continue }
            for agent in raw.body.agents {
                let key = "\(raw.body.session.id)/\(agent.id)"
                if agent.status == "failed", let failure = agent.failure, !failure.isEmpty { reasons[key] = failure }
                else if agent.status != nil, agent.status != "failed" { reasons[key] = nil }
            }
        }
        return reasons
    }
}

/// Which post of a recording to draw.
public enum Moment: Equatable, Sendable, CustomStringConvertible {
    case number(Int)
    /// The latest post with the most cards at work.
    case busy
    /// The latest post with the most cards at work among those where a card has failed with its reason.
    case failed
    case last

    /// `busy`, `failed`, `last`, or the number of a post from 1.
    public init?(_ word: String) {
        switch word {
        case "busy": self = .busy
        case "failed": self = .failed
        case "last": self = .last
        default:
            guard let n = Int(word), n >= 1 else { return nil }
            self = .number(n)
        }
    }

    public var description: String {
        switch self {
        case .number(let n): "\(n)"
        case .busy: "busy"
        case .failed: "failed"
        case .last: "last"
        }
    }
}

public struct RecordingError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}
