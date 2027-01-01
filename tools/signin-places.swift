import AppKit
import Foundation

/// Writes each scenario's calls into a folder. See tools/signin-places.
@main enum SignInPlaces {
    static func main() {
        guard CommandLine.arguments.count >= 2, !CommandLine.arguments[1].hasPrefix("-") else {
            FileHandle.standardError.write(Data("usage: tools/signin-places <folder> [<part of a scenario's name>]\n".utf8))
            exit(64)
        }
        let folder = URL(filePath: CommandLine.arguments[1]), part = CommandLine.arguments.dropFirst(2).first ?? ""
        Scratch.goesWhenStopped()
        // This process alone has the region of a person in the United Kingdom, whatever the Mac's is, and the panel says its times by
        // it.
        UserDefaults.standard.setVolatileDomain(["AppleLocale": "en_GB"], forName: UserDefaults.argumentDomain)
        MainActor.assumeIsolated {
            _ = NSApplication.shared.setActivationPolicy(.prohibited)
            // The bench presses a button as VoiceOver does, in this process, and SwiftUI gives a view its elements only once
            // something asks for them. This tells this process alone that something does.
            _ = NSApplication.shared.perform(NSSelectorFromString("accessibilitySetEnhancedUserInterfaceAttribute:"), with: true as NSNumber)
        }
        Task { @MainActor in
            let failed = await write(wholeSignIns + handbacks + handbacksToAPanelAway + batteriesAtAFailedStep + openingsOverAFailureOnSettings + waysOutOfThePanel + waysOutOfTheSheet + quits + theRest + accountActions + inThePanel + onAShortScreen + theItem,
                                     with: part, into: folder, scratch: Scratch.run)
            exit(failed == 0 ? 0 : 1)
        }
        RunLoop.main.run()
    }

    @MainActor private static func write(_ scenes: [Scene], with part: String, into folder: URL, scratch: URL) async -> Int {
        var failed = 0
        let chosen = scenes.filter { part.isEmpty || $0.name.contains(part) }
        for scene in chosen {
            // Held past a failure, so that what stopped the scenario is printed and the bench ends as after any other.
            var played: Bench?
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let bench = try await scene.app(scratch)
                played = bench
                try await scene.before(bench)
                bench.record.begins()
                try await scene.then(bench)
                let text = (["\(scene.name)", "It starts so: \(scene.start)"] + bench.record.lines).joined(separator: "\n") + "\n"
                try Data(text.utf8).write(to: folder.appending(path: "\(scene.name).txt"))
            } catch {
                failed += 1
                print("\(scene.name) did not play to its end: \(error)")
            }
            await played?.ends()
        }
        print("signin-places: \(chosen.count - failed) of \(chosen.count) scenarios written into \(folder.path)")
        return failed
    }
}
