import AppKit
import DeckHost
import DeckProof
import Foundation
import Kit

// tools/replay: a recording of the Room, played through Kit. The script beside it, tools/replay, says how to run it.

@main
enum ReplayTool {
    enum Mode {
        case json
        case draw(CGSize)
        case perf(CGSize)
        case overITerm(hold: Double, perf: Bool)
    }

    static let usage = """
        tools/replay <recording> [--post <n|busy|failed|last>] --json
        tools/replay <recording> [--post <n|busy|failed|last>] --draw <width>x<height> [--look <light|dark>[,contrast][,transparency]] [--picture <file.png>]
        tools/replay <recording> [--post <n|busy|failed|last>] --perf [<width>x<height>]
        tools/replay <recording> --over-iterm [<seconds>] [--perf]
        """

    static func fail(_ words: String) -> Never {
        FileHandle.standardError.write(Data("tools/replay: \(words)\n".utf8))
        exit(2)
    }

    static func size(_ word: String?) -> CGSize? {
        let parts = word?.split(separator: "x").compactMap { Int($0) } ?? []
        guard parts.count == 2, parts.allSatisfy({ $0 > 0 }) else { return nil }
        return CGSize(width: parts[0], height: parts[1])
    }

    static func look(_ word: String) -> Look {
        var look = Look()
        for part in word.split(separator: ",") {
            switch part {
            case "light": look.scheme = .light
            case "dark": look.scheme = .dark
            case "contrast": look.moreContrast = true
            case "transparency": look.lessTransparency = true
            default: fail("--look takes light or dark, and contrast or transparency after a comma, not \(part).")
            }
        }
        return look
    }

    static func main() {
        var args = Array(CommandLine.arguments.dropFirst())
        var mode: Mode?
        var moment: Moment?
        var look = Look()
        var picture: String?
        var folder: String?
        var over: Double?
        while !args.isEmpty {
            let arg = args.removeFirst()
            switch arg {
            case "--json": mode = .json
            case "--draw":
                guard let size = size(args.first) else { fail("--draw takes a size, such as 1251x280.") }
                mode = .draw(size)
                args.removeFirst()
            case "--perf":
                if let size = size(args.first) {
                    mode = .perf(size)
                    args.removeFirst()
                } else {
                    mode = .perf(CGSize(width: 1251, height: 280))
                }
            case "--over-iterm":
                over = 60
                if let seconds = args.first.flatMap(Double.init), seconds > 0 {
                    over = seconds
                    args.removeFirst()
                }
            case "--post":
                guard let word = args.first, let named = Moment(word) else { fail("--post takes the number of a post from 1, busy, failed or last.") }
                moment = named
                args.removeFirst()
            case "--look":
                guard let word = args.first else { fail("--look takes light or dark.") }
                look = Self.look(word)
                args.removeFirst()
            case "--picture":
                guard let path = args.first else { fail("--picture takes the path of a PNG.") }
                picture = path
                args.removeFirst()
            case _ where arg.hasPrefix("--"): fail("\(arg) is not an option. Run it as\n\(usage)")
            default: folder = arg
            }
        }
        if let over {
            if case .perf = mode { mode = .overITerm(hold: over, perf: true) } else { mode = .overITerm(hold: over, perf: false) }
        }
        guard let folder, let mode else { fail("name a recording and a mode. Run it as\n\(usage)") }
        // A recording by its folder, or by its name in recordings/room/.
        let place = FileManager.default.fileExists(atPath: folder) || folder.contains("/") ? URL(filePath: folder) : Proof.recording(folder)
        let recording: Recording
        let post: Int
        do {
            recording = try Recording(folder: place)
            // Drawn and timed, a recording is at its busiest unless a post is named; its cards, after its last post.
            if case .json = mode { post = try recording.post(moment ?? .last) } else { post = try recording.post(moment ?? .busy) }
        } catch {
            fail("\(error)")
        }

        switch mode {
        case .json:
            print(recording.cards(after: post).json(pretty: true))
        case .draw(let size):
            let name = "\(recording.name)-\(post)-\(Int(size.width))x\(Int(size.height))-\(look.scheme == .dark ? "dark" : "light")"
            let file = picture.map { URL(filePath: $0) } ?? Proof.root.appending(path: ".build/replay/\(name).png")
            run { try await draw(recording, post: post, size: size, look: look, picture: file) }
        case .perf(let size):
            run { try await perf(recording, post: post, size: size) }
        case .overITerm(let hold, let perf):
            // A process the owner never switches to: no Dock icon, no menu, and its panel never takes the keyboard.
            NSApplication.shared.setActivationPolicy(.accessory)
            run(app: true) { try await OverITerm.run(recording, perf: perf, hold: hold) }
        }
    }

    /// Runs work on the main actor while the main run loop turns, as WebKit needs, and exits with its status.
    static func run(app: Bool = false, _ work: @escaping @MainActor () async throws -> Bool) -> Never {
        Task { @MainActor in
            do {
                let passed = try await work()
                let screen = Proof.onScreen()
                if !screen.isEmpty { print("replay: fail: a window of this process was on screen: \(screen.joined(separator: "; "))") }
                exit(passed && screen.isEmpty ? 0 : 1)
            } catch {
                print("replay: fail: \(error)")
                exit(1)
            }
        }
        // A Deck on screen needs the app's event loop, which hands the panel its mouse events.
        if app { NSApplication.shared.run() } else { RunLoop.main.run() }
        exit(1)
    }

    @MainActor
    static func draw(_ recording: Recording, post: Int, size: CGSize, look: Look, picture: URL) async throws -> Bool {
        let drawn = try await Proof.draw(recording, after: post, size: size, look: look, picture: true)
        print("\(recording.name), after post \(post) of \(recording.count), at \(Int(size.width)) by \(Int(size.height)), \(look.scheme == .dark ? "dark" : "light"): \(drawn.cards.count) cards")
        print(drawn.table)
        try FileManager.default.createDirectory(at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        try drawn.picture?.write(to: picture)
        print("The picture is \(picture.path).")
        let failing = drawn.questions.filter(\.must).compactMap { question -> String? in
            let n = drawn.cards.filter { $0.answers[question.id] == .no }.count
            return n == 0 ? nil : "\(n) no on \(question.id)"
        }
        let refused = drawn.refused.isEmpty ? [] : ["\(drawn.refused.count) refused"]
        print(drawn.passes ? "replay: pass" : "replay: fail: \((failing + refused).joined(separator: ", "))")
        return drawn.passes
    }

    @MainActor
    static func perf(_ recording: Recording, post: Int, size: CGSize) async throws -> Bool {
        let ms = { (value: Double) in String(format: "%.2f ms", value) }
        let kit = Proof.timeKit(recording, after: post)
        print("\(recording.name), after post \(post), \(kit.cards) cards: Kit makes the cards and their JSON, \(kit.bytes) bytes, \(kit.samples.count) times on the Room as it stands.")
        print("One push in Kit: median \(ms(kit.percentile(0.5))), 95th percentile \(ms(kit.percentile(0.95))), from \(ms(kit.samples.min() ?? 0)) to \(ms(kit.samples.max() ?? 0)).")
        print(kit.passes ? "kit: pass: \(ms(kit.percentile(0.95))) is within \(ms(Timing.budget))" : "kit: fail: \(ms(kit.percentile(0.95))) is over \(ms(Timing.budget))")
        let timing = try await Proof.time(recording, after: post, size: size)
        print("\(recording.name), after post \(post), \(timing.cards) cards, at \(Int(size.width)) by \(Int(size.height)): \(timing.samples.count * timing.batch) pushes, each changing every card, timed in batches of \(timing.batch), layout forced.")
        print("One push in the page's main thread: median \(ms(timing.percentile(0.5))), 95th percentile \(ms(timing.percentile(0.95))), batches from \(ms(timing.samples.min() ?? 0)) to \(ms(timing.samples.max() ?? 0)). The page holds \(timing.nodes) nodes.")
        if timing.shown != timing.cards { print("Only \(timing.shown) of \(timing.cards) cards show the last push, so the pushes did not all happen.") }
        print(timing.passes ? "page: pass: \(ms(timing.percentile(0.95))) is within \(ms(Timing.budget))" : "page: fail: \(ms(timing.percentile(0.95))) is over \(ms(Timing.budget)), or the pushes did not happen")
        let bridge = try await Proof.timeBridge(recording, after: post, size: size)
        print("One DeckHost.show across the bridge, \(bridge.cards) cards unchanged, \(bridge.samples.count) times: median \(ms(bridge.percentile(0.5))), 95th percentile \(ms(bridge.percentile(0.95))), from \(ms(bridge.samples.min() ?? 0)) to \(ms(bridge.samples.max() ?? 0)).")
        let passed = kit.passes && timing.passes
        print(passed ? "replay: pass: Kit and the page each keep within \(ms(Timing.budget))" : "replay: fail: \([kit.passes ? nil : "Kit", timing.passes ? nil : "the page"].compactMap { $0 }.joined(separator: " and ")) over \(ms(Timing.budget))")
        return passed
    }
}
