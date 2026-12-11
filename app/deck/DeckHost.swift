// The Deck's host: the page in `deck/`, drawn in a WKWebView. It loads the page from a folder through the scheme
// `deck:`, sets its size and its look, shows it a value, asks it scripts, takes its picture and lists what it
// refused. The app puts its view in a window; a test and a tool use a host that no window holds.
//
// The page has no door back into the app: no script message handler. It reaches no network, by construction:
// the folder serves only its own files, each with a policy header the page cannot loosen, a navigation that
// leaves `deck:` is cancelled, no window opens, and the data store keeps nothing.
import AppKit
import Foundation
import WebKit

@MainActor
public final class DeckHost {
    /// The page's contract: the entry document, and the module it loads, whose export `show` takes a value.
    public nonisolated static let entry = "index.html"
    public nonisolated static let module = "./deck.js"
    /// A picture's pixels to the point, whatever the screen.
    public nonisolated static let pixelsPerPoint = 2

    /// How long a call waits for the page before it throws `DeckHostError.noAnswer`. Every file is local, so a
    /// load ends in well under a second, and only a page that waits on something that never comes reaches this.
    public var patience: Duration = .seconds(10)
    public private(set) var look: Look
    /// Called when the page's web content process ends, such as when the system takes back its memory. The page is
    /// gone then, and a call that needs the page throws `notLoaded` until the owner loads it again.
    public var pageEnded: (@MainActor () -> Void)?
    /// The view to put in a window. It is a plain view on purpose: the page is reached only through the host.
    public var view: NSView { webView }

    private let webView: WKWebView
    private let folder: Folder
    private let navigator = Navigator()
    /// The host's own world, where it hears what the page's policy blocked. The page cannot see into it.
    private let hostWorld = WKContentWorld.world(name: "deck-host")
    private var loaded = false

    public init(folder: URL, size: CGSize, look: Look = Look()) {
        self.folder = Folder(folder)
        self.look = look
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(self.folder, forURLScheme: Folder.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: CGRect(origin: .zero, size: Self.whole(size)), configuration: configuration)
        webView.navigationDelegate = navigator
        webView.uiDelegate = navigator
        navigator.ended = { [weak self] in
            guard let self else { return }
            loaded = false
            pageEnded?()
        }
        // The page draws on clear wherever it paints nothing, so the Deck shows what is under its window, and a
        // picture is clear there. The public `underPageBackgroundColor` colours only the area past the page's
        // edges, and the view still paints white under the page; `drawsBackground` is the one switch for that,
        // and the SDK of macOS 27 has no public way to it on WKWebView. Only the Swift `WebPage` exports a clear
        // picture, and it has no size without a SwiftUI view.
        webView.setValue(false, forKey: "drawsBackground")
        apply(look)
    }

    /// Loads the page, and ends when its entry module has run. It throws if the module exports no `show`.
    public func load() async throws {
        loaded = false
        let request = URLRequest(url: URL(string: Folder.origin + Self.entry)!)
        try await within("the load of \(request.url!.absoluteString)") { [self] in
            try await navigator.navigate { webView.load(request) }
            // The document's own load of the module may still be running: an import of the same address waits
            // for it and gives the same module.
            let shows: String?
            do {
                shows = try await evaluate("const m = await import(module); return typeof m.show === 'function'", ["module": Self.module], in: .page)
            } catch DeckHostError.script(let message) {
                throw DeckHostError.loadFailed("the entry module did not run: \(message)")
            }
            guard shows == "true" else { throw DeckHostError.noShow }
        }
        loaded = true
    }

    /// Sets the size in points, rounded to whole points, and ends when the page's own viewport has it.
    public func resize(to size: CGSize) async throws {
        let size = Self.whole(size)
        webView.setFrameSize(size)
        guard loaded else { return }
        try await perform(
            "the size \(Int(size.width)) by \(Int(size.height))",
            "while (innerWidth !== width || innerHeight !== height) await new Promise((r) => setTimeout(r, 4))",
            ["width": Int(size.width), "height": Int(size.height)], in: .page)
    }

    /// Sets the look, and ends when the page's colour scheme and root attributes have it. A look set before
    /// `load()` is on the page's root before its first script runs.
    public func setLook(_ look: Look) async throws {
        self.look = look
        apply(look)
        guard loaded else { return }
        try await perform(
            "the look",
            look.script + "\nwhile (matchMedia('(prefers-color-scheme: dark)').matches !== dark) await new Promise((r) => setTimeout(r, 4))",
            ["dark": look.scheme == .dark], in: .page)
    }

    /// Hands a value to the entry module's `show`, as the JSON it encodes to, and ends when `show` has returned.
    public func show(_ value: some Encodable) async throws {
        try await perform("show", "const m = await import(module); await m.show(value)", ["module": Self.module, "value": value], in: .page)
    }

    /// Hands a value to `show`, and decodes what `show` answers.
    public func show<Answer: Decodable>(_ value: some Encodable, answer: Answer.Type) async throws -> Answer {
        let answer = try await perform("show", "const m = await import(module); return await m.show(value)", ["module": Self.module, "value": value], in: .page)
        return try JSONDecoder().decode(Answer.self, from: Data((answer ?? "null").utf8))
    }

    /// Runs a script in the page and decodes its answer. The script is the body of an async function: it may
    /// `await`, and what it returns is sent back as JSON. Each argument arrives as a variable of its name,
    /// decoded from the JSON its value encodes to.
    public func ask<Answer: Decodable>(
        _ script: String, _ arguments: [String: any Encodable] = [:], as type: Answer.Type = Answer.self
    ) async throws -> Answer {
        let answer = try await perform("a script", script, arguments, in: .page)
        return try JSONDecoder().decode(Answer.self, from: Data((answer ?? "null").utf8))
    }

    /// Runs a script in the page for what it does, and drops its answer.
    public func run(_ script: String, _ arguments: [String: any Encodable] = [:]) async throws {
        try await perform("a script", script, arguments, in: .page)
    }

    /// The page as a PNG, at two pixels to the point, clear where the page paints nothing.
    public func picture() async throws -> Data {
        guard loaded else { throw DeckHostError.notLoaded }
        let bounds = webView.bounds
        let pixels = (width: Int(bounds.width) * Self.pixelsPerPoint, height: Int(bounds.height) * Self.pixelsPerPoint)
        return try await within("the picture") { [webView] in
            let configuration = WKSnapshotConfiguration()
            configuration.rect = bounds
            configuration.snapshotWidth = NSNumber(value: pixels.width)
            configuration.afterScreenUpdates = true
            let image = try await webView.takeSnapshot(configuration: configuration)
            guard let taken = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw DeckHostError.picture("the snapshot holds no bitmap")
            }
            // WebKit reads the snapshot's width in points and draws it at the main screen's scale, so a screen of two
            // pixels to the point gives twice the pixels asked for. The picture is drawn down to the pixels asked for.
            let cg = taken.width > pixels.width ? Self.drawn(taken, width: pixels.width, height: pixels.height) ?? taken : taken
            guard cg.width == pixels.width, cg.height == pixels.height else {
                throw DeckHostError.picture("it is \(cg.width) by \(cg.height) pixels, not \(pixels.width) by \(pixels.height)")
            }
            guard let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                throw DeckHostError.picture("the bitmap gave no PNG")
            }
            return png
        }
    }

    /// A bitmap drawn at the given size, its clear pixels kept clear, or nil when the sizes are not of one shape.
    private nonisolated static func drawn(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard image.width * height == image.height * width,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Every request the host did not let through since it was made: the files it would not serve, the
    /// navigations and windows it stopped, and what the page's policy blocked in the page since its last load.
    public func refused() async throws -> [Refusal] {
        let native = folder.refused + navigator.refused
        guard loaded else { return native }
        let heard = try await perform("the refusals", "return heard", [:], in: hostWorld)
        return native + (try JSONDecoder().decode([String].self, from: Data((heard ?? "[]").utf8))).map { Refusal(.policy, $0) }
    }

    // MARK: - The bridge

    private static func whole(_ size: CGSize) -> CGSize {
        CGSize(width: size.width.rounded(), height: size.height.rounded())
    }

    /// Puts the look on the view and on every document the view loads from now on.
    private func apply(_ look: Look) {
        webView.appearance = NSAppearance(named: look.scheme == .dark ? .darkAqua : .aqua)
        let scripts = webView.configuration.userContentController
        scripts.removeAllUserScripts()
        let listen = """
            globalThis.heard = [];
            document.addEventListener("securitypolicyviolation", (event) => heard.push(event.blockedURI));
            """
        for source in [listen, look.script] {
            scripts.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: hostWorld))
        }
    }

    /// A call of the loaded page, within the host's patience.
    @discardableResult
    private func perform(_ what: String, _ body: String, _ arguments: [String: any Encodable], in world: WKContentWorld) async throws -> String? {
        guard loaded else { throw DeckHostError.notLoaded }
        return try await within(what) { [self] in try await evaluate(body, arguments, in: world) }
    }

    /// Runs a function body through `callAsyncJavaScript`, which takes its arguments as values and never splices
    /// them into source. Each argument goes as the JSON it encodes to and is parsed in the page, so a boolean
    /// stays a boolean and a number a number. The answer comes back as JSON text, or nil for nothing.
    private func evaluate(_ body: String, _ arguments: [String: any Encodable], in world: WKContentWorld) async throws -> String? {
        let encoder = JSONEncoder()
        let json = try arguments.mapValues { String(decoding: try encoder.encode($0), as: UTF8.self) }
        let parse = json.keys.sorted().map { "\($0) = JSON.parse(\($0));" }.joined(separator: "\n")
        let wrapped = """
            \(parse)
            const answer = await (async () => {
            \(body)
            })();
            return answer === undefined ? null : JSON.stringify(answer);
            """
        do {
            return try await webView.callAsyncJavaScript(wrapped, arguments: json, contentWorld: world) as? String
        } catch let error as NSError where error.domain == WKErrorDomain {
            throw DeckHostError.script(error.userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
        }
    }

    /// Runs work on the main actor, and throws `noAnswer` if it has not ended within the patience. The work is
    /// cancelled then; a script the page never answers is left to WebKit, which ends it with the page.
    private func within<T: Sendable>(_ what: String, _ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let patience = patience
        let once = Once<T>()
        return try await withCheckedThrowingContinuation { continuation in
            once.continuation = continuation
            let worker = Task { @MainActor in
                do { once.end(.success(try await work())) } catch { once.end(.failure(error)) }
            }
            once.timer = Task { @MainActor in
                try? await Task.sleep(for: patience)
                guard !Task.isCancelled else { return }
                worker.cancel()
                once.end(.failure(DeckHostError.noAnswer(what, after: patience)))
            }
        }
    }
}

/// The one ending of a call that either its work or its timer ends.
@MainActor
private final class Once<T: Sendable> {
    var continuation: CheckedContinuation<T, any Error>?
    var timer: Task<Void, Never>?

    func end(_ result: Result<T, any Error>) {
        timer?.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }
}
