import AppKit
import DeckHost
import DeckPanel
import DeckProof
import Foundation
import Kit

// tools/replay: a recording of the Room, played through Kit. The script beside it, tools/replay, says how to run it.

/// Every line goes out as it is printed. print buffers a whole run when its output is a file or a pipe, so a caller that
/// waits for a line, such as "The Deck is over", would see it only after the Deck was gone.
func print(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

/// How a run ended, which its last line says, once.
struct Verdict {
    enum Kind { case pass, fail, notTried }
    let kind: Kind
    let detail: String

    static func pass(_ detail: String = "") -> Verdict { Verdict(kind: .pass, detail: detail) }
    static func fail(_ detail: String) -> Verdict { Verdict(kind: .fail, detail: detail) }

    var line: String {
        let word = kind == .pass ? "pass" : kind == .fail ? "fail" : "not tried"
        return detail.isEmpty ? "replay: \(word)" : "replay: \(word): \(detail)"
    }
}

@main
enum ReplayTool {
    enum Mode {
        case json
        case draw(CGSize)
        case perf(CGSize)
        case overITerm(hold: Double, perf: Bool, frames: Bool)
        case readFrames(String)
    }

    static let usage = """
        tools/replay <recording> [--post <n|busy|failed|last>] --json
        tools/replay <recording> [--post <n|busy|failed|last>] --draw <width>x<height> [--look <light|dark>[,contrast][,transparency]] [--pointer] [--picture <file.png>]
        tools/replay <recording> [--post <n|busy|failed|last>] --perf [<width>x<height>]
        tools/replay <recording> --over-iterm [<seconds>] [--perf] [--frames]
        tools/replay --read-frames <file.json>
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
        var frames = false
        var pointer = false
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
            case "--frames": frames = true
            case "--pointer": pointer = true
            case "--read-frames":
                guard let path = args.first else { fail("--read-frames takes the path of a JSON file of frames.") }
                mode = .readFrames(path)
                args.removeFirst()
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
            if case .perf = mode { mode = .overITerm(hold: over, perf: true, frames: frames) } else { mode = .overITerm(hold: over, perf: false, frames: frames) }
        }
        if case .readFrames(let path) = mode {
            readFrames(path)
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
        case .readFrames: break
        case .json:
            print(recording.cards(after: post).json(pretty: true))
        case .draw(let size):
            let name = "\(recording.name)-\(post)-\(Int(size.width))x\(Int(size.height))-\(look.scheme == .dark ? "dark" : "light")\(pointer ? "-pointer" : "")"
            let file = picture.map { URL(filePath: $0) } ?? Proof.root.appending(path: ".build/replay/\(name).png")
            run { try await draw(recording, post: post, size: size, look: look, pointer: pointer, picture: file) }
        case .perf(let size):
            run { try await perf(recording, post: post, size: size) }
        case .overITerm(let hold, let perf, let frames):
            // A process the owner never switches to: no Dock icon, no menu, and its panel never takes the keyboard.
            NSApplication.shared.setActivationPolicy(.accessory)
            run(app: true) { try await OverITerm.run(recording, perf: perf, hold: hold, frames: frames) }
        }
    }

    /// Plays the frames of a file through the reading of a drag, with no screen, and prints what it says.
    static func readFrames(_ path: String) -> Never {
        do {
            let samples = try JSONDecoder().decode([DragSample].self, from: Data(contentsOf: URL(filePath: path)))
            Drag.read(samples, frames: true).lines.forEach { print($0) }
            exit(0)
        } catch {
            fail("\(path) is not a JSON array of frames: \(error)")
        }
    }

    /// Runs work on the main actor while the main run loop turns, as WebKit needs, and exits with its status. The last
    /// line is the one verdict, after the check that no window of this process is left on screen.
    static func run(app: Bool = false, _ work: @escaping @MainActor () async throws -> Verdict) -> Never {
        Task { @MainActor in
            var verdict: Verdict
            do { verdict = try await work() } catch { verdict = .fail("\(error)") }
            // A window ordered out or closed leaves the system's list only after the run loop has turned once, because
            // AppKit sends the order to the window server at the end of its turn. So the list is read again, for two
            // seconds at most, and a window that stays is one the work left behind.
            var screen = Proof.onScreen()
            for _ in 0..<40 where !screen.isEmpty {
                try? await Task.sleep(for: .milliseconds(50))
                screen = Proof.onScreen()
            }
            if !screen.isEmpty { verdict = .fail("a window of this process was on screen: \(screen.joined(separator: "; "))") }
            print(verdict.line)
            exit(verdict.kind == .pass ? 0 : verdict.kind == .fail ? 1 : 3)
        }
        // A Deck on screen needs the app's event loop, which hands the panel its mouse events.
        if app { NSApplication.shared.run() } else { RunLoop.main.run() }
        exit(1)
    }

    @MainActor
    static func draw(_ recording: Recording, post: Int, size: CGSize, look: Look, pointer: Bool, picture: URL) async throws -> Verdict {
        let drawn = try await Proof.draw(recording, after: post, size: size, look: look, picture: true)
        print("\(recording.name), after post \(post) of \(recording.count), at \(Int(size.width)) by \(Int(size.height)), \(look.scheme == .dark ? "dark" : "light"): \(drawn.cards.count) cards")
        print(drawn.table)
        try FileManager.default.createDirectory(at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (pointer ? drawn.picture.flatMap { underPointer($0, size: size, look: look) } : drawn.picture)?.write(to: picture)
        print("The picture is \(picture.path).")
        let failing = drawn.questions.filter(\.must).compactMap { question -> String? in
            let n = drawn.cards.filter { $0.answers[question.id] == .no }.count
            return n == 0 ? nil : "\(n) no on \(question.id)"
        }
        let refused = drawn.refused.isEmpty ? [] : ["\(drawn.refused.count) refused"]
        return drawn.passes ? .pass() : .fail((failing + refused).joined(separator: ", "))
    }

    /// The Deck with the pointer on it: the page's picture, cut to the glass's round corners, and over it what the panel
    /// itself draws there, the hide button.
    @MainActor
    static func underPointer(_ page: Data, size: CGSize, look: Look) -> Data? {
        guard let page = NSBitmapImageRep(data: page)?.cgImage, let over = Panel.overPage(size: size, look: look),
              let context = CGContext(data: nil, width: page.width, height: page.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let whole = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        let corner = Tokens.DeckWindow.corner * Double(DeckHost.pixelsPerPoint)
        context.addPath(CGPath(roundedRect: whole, cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.clip()
        context.draw(page, in: whole)
        context.draw(over, in: whole)
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    @MainActor
    static func perf(_ recording: Recording, post: Int, size: CGSize) async throws -> Verdict {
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
        return passed ? .pass("Kit and the page each keep within \(ms(Timing.budget))") : .fail("\([kit.passes ? nil : "Kit", timing.passes ? nil : "the page"].compactMap { $0 }.joined(separator: " and ")) over \(ms(Timing.budget))")
    }
}
