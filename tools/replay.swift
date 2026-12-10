import Foundation
import Kit

// tools/replay: a recording of the Room, played through Kit. The script beside it, tools/replay, says how to run it.

/// One post as the hub took it: `{"at": <ms>, "pid": <the poster's process>, "body": <the post>}`.
struct Recorded: Decodable {
    var at: Int64
    var pid: Int32
    var body: SessionPost
}

@main
enum ReplayTool {
    static func fail(_ words: String) -> Never {
        FileHandle.standardError.write(Data("tools/replay: \(words)\n".utf8))
        exit(2)
    }

    static func main() {
        var args = Array(CommandLine.arguments.dropFirst())
        var json = false
        var upTo: Int?
        var folder: String?
        while !args.isEmpty {
            let arg = args.removeFirst()
            switch arg {
            case "--json": json = true
            case "--post":
                guard let n = args.first.flatMap({ Int($0) }), n >= 1 else { fail("--post takes the number of a post, from 1.") }
                upTo = n
                args.removeFirst()
            case _ where arg.hasPrefix("--"): fail("\(arg) is not an option. Run it as tools/replay <recording folder> --json [--post <n>].")
            default: folder = arg
            }
        }
        guard let folder else { fail("name a recording's folder, such as recordings/room/three-levels.") }
        guard json else { fail("only --json is built yet: it prints the cards. Run it as tools/replay \(folder) --json [--post <n>].") }

        let file = URL(filePath: folder).appending(path: "posts.jsonl")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { fail("\(file.path) cannot be read.") }
        let posts: [Recorded] = text.split(separator: "\n").enumerated().map { index, line in
            do {
                return try JSONDecoder().decode(Recorded.self, from: Data(line.utf8))
            } catch {
                fail("posts.jsonl:\(index + 1) does not decode: \(error)")
            }
        }
        guard !posts.isEmpty else { fail("\(file.path) holds no post.") }
        let n = upTo ?? posts.count
        guard n <= posts.count else { fail("the recording holds \(posts.count) posts, so --post \(n) is past its end.") }

        var room = Room()
        for post in posts[..<n] { _ = room.take(post.body, from: post.pid, at: post.at) }
        let last = posts[n - 1]
        print(room.cards(for: [last.pid], at: last.at).json(pretty: true))
    }
}
