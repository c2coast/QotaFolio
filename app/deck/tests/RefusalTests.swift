// The page reaches nothing but its own folder: a request to the network fails and is listed, a navigation that
// leaves deck: and a new window are stopped and listed, and a file outside the folder is not served.
import DeckHost
import Foundation
import Testing

@MainActor
@Suite("What the Deck's host refuses")
struct RefusalTests {
    @Test("A fetch of an https address fails, and the host lists it as refused by the policy")
    func fetch() async throws {
        let host = try await Page.host()
        let answer: String = try await host.ask(
            "try { await fetch('https://example.com/'); return 'reached' } catch (error) { return 'failed' }")
        #expect(answer == "failed")
        let image: String = try await host.ask("""
            return await new Promise((done) => {
              const image = new Image();
              image.onload = () => done('loaded');
              image.onerror = () => done('failed');
              image.src = 'https://example.com/a.png';
            })
            """)
        #expect(image == "failed")
        #expect(try await host.refused() == [Refusal(.policy, "https://example.com/"), Refusal(.policy, "https://example.com/a.png")])
    }

    @Test("A navigation that leaves deck: and a new window are stopped and listed, and the page stays")
    func navigation() async throws {
        let host = try await Page.host()
        try await host.run("location.href = 'https://example.com/'")
        try await host.run("window.open('https://example.com/other')")
        let address: String = try await host.ask("return location.href")
        #expect(address == "deck://app/index.html")
        #expect(try await host.refused() == [Refusal(.navigation, "https://example.com/"), Refusal(.window, "https://example.com/other")])
    }

    @Test("A file outside the folder is not served, by a path that steps out or by a link that points out")
    func outside() async throws {
        let place = URL(filePath: NSTemporaryDirectory()).appending(path: "deck-host-\(UUID().uuidString.prefix(8))")
        let folder = place.appending(path: "page")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        try FileManager.default.copyItem(at: Page.folder, to: folder)
        try Data("export const secret = 1;\n".utf8).write(to: place.appending(path: "secret.js"))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "link.js"), withDestinationURL: place.appending(path: "secret.js"))

        let host = try await Page.host(folder: folder)
        let tried = ["./card.js", "./..%2Fsecret.js", "./%2E%2E%2Fsecret.js", "./link.js", "./nothing.js"]
        let answers: [String] = try await host.ask("""
            const answers = [];
            for (const address of tried) {
              try { await import(address); answers.push('served') } catch (error) { answers.push('refused') }
            }
            return answers
            """, ["tried": tried])
        #expect(answers == ["served", "refused", "refused", "refused", "refused"])
        #expect(try await host.refused().map(\.kind) == [.outside, .outside, .outside, .missing])
    }
}
