// The host draws the page as the Deck needs it: the modules run, a value arrives whole, the four sizes lay out,
// the look reaches the page, and a picture is clear where the page is clear, at two pixels to the point.
import AppKit
import DeckHost
import Foundation
import Testing

@MainActor
@Suite("The Deck's host")
struct DeckHostTests {
    @Test("The load ends when the entry module and the module it imports have run, and show runs")
    func load() async throws {
        let host = try await Page.host()
        try await host.show(Shown.three)
        let names: [String] = try await host.ask("return [...document.querySelectorAll('.card')].map((n) => n.textContent)")
        #expect(names == Shown.three.cards.map(\.name))
    }

    @Test("show hands back what the page's show answers")
    func showAnswers() async throws {
        struct Drawn: Decodable, Equatable { let drawn: Int }
        let host = try await Page.host()
        #expect(try await host.show(Shown.three, answer: Drawn.self) == Drawn(drawn: 3))
    }

    @Test("When the page's process ends, the host tells its owner, refuses calls, and loads again", .timeLimit(.minutes(1)))
    func pageEnds() async throws {
        let host = try await Page.host()
        try await host.show(Shown.three)
        var told = 0
        host.pageEnded = { told += 1 }
        // The page's process ends as the system ends it when it takes back memory: killed. WebKit names it only through
        // the web view's private key, which this test reads.
        let process = try #require(host.view.value(forKey: "_webProcessIdentifier") as? Int32)
        try #require(process > 0 && kill(process, SIGKILL) == 0)
        while told == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(told == 1)
        await #expect(throws: DeckHostError.notLoaded) { try await host.run("return 1") }
        try await host.load()
        let shown: Shown? = try await host.ask("return (await import('./deck.js')).shown")
        #expect(shown == nil)
    }

    @Test("A value arrives whole: a boolean is still a boolean, a missing value is missing, and text is as it was")
    func valueArrivesWhole() async throws {
        let host = try await Page.host()
        try await host.show(Shown.three)
        let shown: Shown = try await host.ask("return (await import('./deck.js')).shown")
        #expect(shown == Shown.three)
        let types: [String] = try await host.ask(
            "const c = (await import('./deck.js')).shown.cards[1]; return [typeof c.failed, typeof c.percent, typeof c.ratio, typeof c.words]")
        #expect(types == ["boolean", "number", "number", "object"])
        let arguments: [String] = try await host.ask("return [typeof flag, typeof n, text]", ["flag": false, "n": 3, "text": "a \"b\""])
        #expect(arguments == ["boolean", "number", "a \"b\""])
    }

    @Test("Each of the four sizes reaches the page's viewport and its layout", arguments: [
        CGSize(width: 1180, height: 112), CGSize(width: 1251, height: 260), CGSize(width: 320, height: 260), CGSize(width: 760, height: 540),
    ])
    func size(_ size: CGSize) async throws {
        let host = try await Page.host(CGSize(width: 500, height: 500))
        try await host.show(Shown.three)
        try await host.resize(to: size)
        let viewport: [Double] = try await host.ask(
            "const r = document.getElementById('cards').getBoundingClientRect(); return [innerWidth, innerHeight, r.width, r.height]")
        let (width, height) = (Double(size.width), Double(size.height))
        #expect(viewport == [width, height, width, height])
        let card: [Double] = try await host.ask(
            "const r = document.querySelector('.card').getBoundingClientRect(); return [r.height]")
        #expect(card == [height - 16])
    }

    @Test("Dark flips the page's colour scheme, and light flips it back")
    func scheme() async throws {
        let host = try await Page.host()
        let scheme = "return [String(matchMedia('(prefers-color-scheme: dark)').matches), getComputedStyle(document.documentElement).color]"
        let light: [String] = try await host.ask(scheme)
        #expect(light == ["false", "rgb(10, 20, 30)"])
        try await host.setLook(Look(.dark))
        let dark: [String] = try await host.ask(scheme)
        #expect(dark == ["true", "rgb(240, 230, 220)"])
        try await host.setLook(Look(.light))
        let back: [String] = try await host.ask(scheme)
        #expect(back == light)
    }

    @Test("Each of the three settings arrives as its attribute on the root, before the page's first script runs")
    func attributes() async throws {
        let all = Look(.dark, moreContrast: true, lessMotion: true, lessTransparency: true)
        let host = try await Page.host(look: all)
        let first: [String: String] = try await host.ask("return (await import('./deck.js')).firstLook")
        #expect(first == ["contrast": "more", "motion": "reduce", "transparency": "reduce"])
        for (look, expected) in [
            (Look(moreContrast: true), ["contrast": "more"]),
            (Look(lessMotion: true), ["motion": "reduce"]),
            (Look(lessTransparency: true), ["transparency": "reduce"]),
            (Look(), [:]),
        ] {
            try await host.setLook(look)
            let now: [String: String] = try await host.ask("return { ...document.documentElement.dataset }")
            #expect(now == expected)
        }
    }

    @Test("A picture is twice the size in points, clear where the page is clear, in light and in dark", arguments: [Look.Scheme.light, .dark])
    func picture(_ scheme: Look.Scheme) async throws {
        let host = try await Page.host(CGSize(width: 320, height: 260), look: Look(scheme))
        try await host.show(Shown(cards: [Shown.three.cards[2]]))
        let png = try await host.picture()
        let pixels = try Pixel.size(png)
        #expect(pixels == [640, 520])
        // The padding of 8 points is clear: 4 pixels in.
        let gap = try Pixel(png, x: 4, y: 4)
        #expect(gap.alpha == 0)
        // The card fills the rest, in rgb(200, 40, 40).
        let card = try Pixel(png, x: 320, y: 260)
        #expect(card.alpha == 1)
        #expect(abs(card.red - 200.0 / 255) < 0.02 && abs(card.green - 40.0 / 255) < 0.02)
    }

    @Test("A call before the load throws, and so does a script that throws, with the page's message")
    func errors() async throws {
        let host = DeckHost(folder: Page.folder, size: CGSize(width: 320, height: 260))
        await #expect(throws: DeckHostError.notLoaded) { try await host.run("return 1") }
        try await host.load()
        await #expect(throws: DeckHostError.script("Error: no such card")) { try await host.run("throw new Error('no such card')") }
    }

    @Test("A folder with no entry, and an entry module with no show, fail their load and say why")
    func loadFails() async throws {
        let place = URL(filePath: NSTemporaryDirectory()).appending(path: "deck-host-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let empty = DeckHost(folder: place, size: CGSize(width: 320, height: 260))
        do {
            try await empty.load()
            Issue.record("The load of a folder with no entry ended.")
        } catch DeckHostError.loadFailed(_) {}
        #expect(try await empty.refused() == [Refusal(.missing, "deck://app/index.html")])

        try FileManager.default.copyItem(at: Page.folder.appending(path: "index.html"), to: place.appending(path: "index.html"))
        try Data("export const other = 1;\n".utf8).write(to: place.appending(path: "deck.js"))
        let showless = DeckHost(folder: place, size: CGSize(width: 320, height: 260))
        await #expect(throws: DeckHostError.noShow) { try await showless.load() }
    }

    @Test("A page that never answers is told within the patience")
    func patience() async throws {
        let host = try await Page.host()
        host.patience = .milliseconds(300)
        await #expect(throws: DeckHostError.noAnswer("a script", after: .milliseconds(300))) {
            try await host.run("await new Promise(() => {})")
        }
        let still: Int = try await host.ask("return 2")
        #expect(still == 2)
    }
}
