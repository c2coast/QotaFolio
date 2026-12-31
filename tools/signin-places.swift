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
        let scratch = FileManager.default.temporaryDirectory.appending(path: "qf-signin-places-\(UUID().uuidString)")
        // The panel says its times as a person in London reads them, for this process alone. Set on the views in place of here, the
        // region gives the menus' items another title.
        UserDefaults.standard.setVolatileDomain(["AppleLocale": "en_GB"], forName: UserDefaults.argumentDomain)
        MainActor.assumeIsolated {
            _ = NSApplication.shared.setActivationPolicy(.prohibited)
            // The bench presses a button as VoiceOver does, in this process, and SwiftUI gives a view its elements only once
            // something asks for them. This tells this process alone that something does.
            _ = NSApplication.shared.perform(NSSelectorFromString("accessibilitySetEnhancedUserInterfaceAttribute:"), with: true as NSNumber)
        }
        Task { @MainActor in
            let failed = await write(wholeSignIns + handbacks + handbacksToAPanelAway + batteriesAtAFailedStep + openingsOverAFailureOnSettings + waysOutOfThePanel + waysOutOfTheSheet + quits + theRest + accountActions + inThePanel,
                                     with: part, into: folder, scratch: scratch)
            try? FileManager.default.removeItem(at: scratch)
            exit(failed == 0 ? 0 : 1)
        }
        RunLoop.main.run()
    }

    @MainActor private static func write(_ scenes: [Scene], with part: String, into folder: URL, scratch: URL) async -> Int {
        var failed = 0
        let chosen = scenes.filter { part.isEmpty || $0.name.contains(part) }
        for scene in chosen {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let bench = try await scene.app(scratch)
                try await scene.before(bench)
                bench.record.begins()
                try await scene.then(bench)
                let text = (["\(scene.name)", "It starts so: \(scene.start)"] + bench.record.lines).joined(separator: "\n") + "\n"
                try Data(text.utf8).write(to: folder.appending(path: "\(scene.name).txt"))
                await bench.ends()
            } catch {
                failed += 1
                print("\(scene.name) did not play to its end: \(error)")
            }
        }
        print("signin-places: \(chosen.count - failed) of \(chosen.count) scenarios written into \(folder.path)")
        return failed
    }
}
