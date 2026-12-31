import Foundation
import Kit
@testable import QotaFolioKit

// The scenarios of tools/signin-places that ask one thing of every step: each way that a person or macOS leaves the panel
// or the sheet, and the quit. Beside them are a panel that is away when the browser's part ends, and the batteries pressed at
// a failed step that he has heard or has not, in the panel and on Settings. And the few that stand alone: Uninstall's, the
// stage's switch, and a panel with no batteries.

/// A step of a sign-in, brought about in a place.
enum Step: String, CaseIterable {
    case naming, starting, browser, code, finishing, saving, failed

    var words: String {
        switch self {
        case .naming: "the form, with the name typed"
        case .starting: "the start"
        case .browser: "the wait for the browser"
        case .code: "the code"
        case .finishing: "the finish"
        case .saving: "the save"
        case .failed: "a refusal in the browser"
        }
    }

    @MainActor func comes(to bench: Bench, in place: Place) async throws {
        try await bench.pressesAdd(in: place == .sheet ? .settings : .panel)
        try await bench.types("Personal", in: place)
        if self == .naming { return }
        if self == .code { try await bench.choosesChatGPT(in: place) }
        try await bench.continues(in: place)
        if self == .starting { return }
        if self == .code { return try await bench.codeComes() }
        try await bench.pageOpens()
        if self == .browser { return }
        if self == .failed { return try await bench.deniesInBrowser() }
        try await bench.approvesInBrowser()
        if self == .saving { try await bench.grantComes() }
    }
}

/// A way of leaving the panel.
enum Way: String, CaseIterable {
    case batteries = "the-batteries", escape, elsewhere = "a-click-in-another-app", here = "a-click-in-another-window", settings = "settings-opening",
         system = "mission-control"

    @MainActor func happens(on bench: Bench) async throws {
        switch self {
        case .batteries: try await bench.pressesBatteries()
        case .escape: try await bench.pressesEscape(in: .panel)
        case .elsewhere: try await bench.clicksInAnotherApp()
        case .here: try await bench.clicksInAnotherWindow()
        case .settings: try await bench.opensSettings()
        case .system: try await bench.systemTakesPanel()
        }
    }
}

/// The panel left by each way at each step, and opened again.
@MainActor let waysOutOfThePanel: [Scene] = Way.allCases.flatMap { way in
    [Scene(name: "leave-panel-by-\(way.rawValue)-at-no-sign-in", start: "The account Work is connected, the panel is open on it, and Settings was never opened.",
           app: { try await Bench(accounts: ["Work"], in: $0) }, before: { try await $0.pressesBatteries() }) {
        try await way.happens(on: $0)
        try await $0.pressesBatteries()
    }] + Step.allCases.map { step in
        Scene(name: "leave-panel-by-\(way.rawValue)-at-\(step.rawValue)",
              start: "The list is empty. The panel is open, and in it is \(step.words). Settings was never opened.", before: {
            try await $0.pressesBatteries()
            try await step.comes(to: $0, in: .panel)
        }) {
            try await way.happens(on: $0)
            if !$0.panelIsShown { try await $0.pressesBatteries() }
        }
    }
}

/// A panel that is away when the browser hands back, at both ends of the browser's part, or when the time runs out.
@MainActor let handbacksToAPanelAway: [Scene] = [Way.batteries, .system].flatMap { way in
    let start = "The list is empty, and Settings was never opened. A sign-in from the panel waits for the browser, and the panel was put away by \(way == .system ? "macOS" : "the batteries")."
    let before: @MainActor (Bench) async throws -> Void = {
        try await $0.pressesBatteries()
        try await Step.browser.comes(to: $0, in: .panel)
        try await way.happens(on: $0)
    }
    let by = way == .system ? "by-macos" : "by-the-batteries"
    return [
        Scene(name: "panel-away-\(by)-approval", start: start, before: before) {
            try await $0.approvesInBrowser()
            try await $0.finishes()
        },
        Scene(name: "panel-away-\(by)-refusal", start: start, before: before) { try await $0.deniesInBrowser() },
        Scene(name: "panel-away-\(by)-out-of-time", start: start, before: before) {
            try await $0.passes(.seconds(600), "Ten minutes pass, and nobody is at the browser.", until: "failed")
        },
        Scene(name: "panel-away-\(by)-out-of-time-and-opened-after", start: start, before: before) {
            try await $0.passes(.seconds(600), "Ten minutes pass, and nobody is at the browser.", until: "failed")
            if !$0.panelIsShown { try await $0.pressesBatteries() }
        },
    ]
}

/// The batteries pressed on a panel that holds a failed step: one that came while he was in another app, and one that he had
/// before him with the keyboard in the panel.
@MainActor let batteriesAtAFailedStep: [Scene] = {
    let start = "The list is empty, and Settings was never opened. A sign-in waits for the browser, and the panel is open."
    let before: @MainActor (Bench) async throws -> Void = {
        try await $0.pressesBatteries()
        try await Step.browser.comes(to: $0, in: .panel)
    }
    let time = "Ten minutes pass, and nobody is at the browser."
    return [
        Scene(name: "batteries-at-a-failure-behind-his-work", start: start, before: before) {
            try await $0.passes(.seconds(600), time, until: "failed")
            for _ in 0..<4 { try await $0.pressesBatteries() }
        },
        Scene(name: "batteries-at-a-failure-he-clicked-into", start: start, before: before) {
            try await $0.passes(.seconds(600), time, until: "failed")
            try await $0.comesBack(to: .panel)
            for _ in 0..<2 { try await $0.pressesBatteries() }
        },
        Scene(name: "batteries-at-a-failure-before-his-eyes", start: start, before: before) {
            try await $0.comesBack(to: .panel)
            try await $0.passes(.seconds(600), "Ten minutes pass, and he does not go to the browser again.", until: "failed")
            for _ in 0..<2 { try await $0.pressesBatteries() }
        },
        Scene(name: "batteries-at-a-failure-that-came-while-he-had-turned-away",
              start: "The account Work is connected, and Settings was never opened. A sign-in waits for the browser, and the panel is open.",
              app: { try await Bench(accounts: ["Work"], in: $0) }, before: before) {
            try await $0.approvesInBrowser()
            try await $0.clicksInAnotherApp()
            try await $0.grantComes(of: "acct-0", until: "failed")
            for _ in 0..<4 { try await $0.pressesBatteries() }
        },
    ]
}()

/// He opens the panel while a failed step waits on Settings' sheet: one that came while he was in another app, and one that he
/// has heard there.
@MainActor let openingsOverAFailureOnSettings: [Scene] = {
    let start = "The list is empty. A sign-in on Settings' sheet waits for the browser, and the panel was never opened."
    let before: @MainActor (Bench) async throws -> Void = {
        try await $0.opensSettings()
        try await Step.browser.comes(to: $0, in: .sheet)
    }
    let time = "Ten minutes pass, and nobody is at the browser."
    return [
        Scene(name: "panel-opened-with-an-unheard-failure-on-settings", start: start, before: before) {
            try await $0.passes(.seconds(600), time, until: "failed")
            for _ in 0..<2 { try await $0.pressesBatteries() }
        },
        Scene(name: "panel-opened-with-a-heard-failure-on-settings", start: start, before: before) {
            try await $0.passes(.seconds(600), time, until: "failed")
            try await $0.comesBack(to: .sheet)
            try await $0.clicksInAnotherApp()
            for _ in 0..<2 { try await $0.pressesBatteries() }
        },
    ]
}()

/// The sheet on Settings at each step: Escape in it, the panel opened over it and left by each way, and the sheet closed by
/// SwiftUI.
@MainActor let waysOutOfTheSheet: [Scene] = Step.allCases.flatMap { step in
    let start = "The list is empty. Settings is open, and on its sheet is \(step.words)."
    let before: @MainActor (Bench) async throws -> Void = {
        try await $0.opensSettings()
        try await step.comes(to: $0, in: .sheet)
    }
    return [
        Scene(name: "sheet-escape-at-\(step.rawValue)", start: start + " The panel is away.", before: before) { try await $0.pressesEscape(in: .sheet) },
        Scene(name: "sheet-closed-by-swiftui-at-\(step.rawValue)", start: start + " The panel is away.", before: before) { try await $0.closesSheet() },
        Scene(name: "panel-over-the-sheet-at-\(step.rawValue)", start: start + " The panel is away.", before: before) {
            for way in [Way.batteries, .escape, .elsewhere, .here] {
                try await $0.pressesBatteries()
                try await way.happens(on: $0)
            }
            try await $0.pressesBatteries()
            try await $0.pressesEscape(in: .sheet)
        },
    ]
}

/// The quit at each step, in the panel and on Settings.
@MainActor let quits: [Scene] = [Place.panel, .sheet].flatMap { place in
    Step.allCases.map { step in
        Scene(name: "quit-\(place == .panel ? "panel" : "settings")-at-\(step.rawValue)",
              start: "The list is empty. \(place == .panel ? "The panel is open, and in it" : "Settings is open, and on its sheet") is \(step.words).", before: {
            if place == .panel { try await $0.pressesBatteries() } else { try await $0.opensSettings() }
            try await step.comes(to: $0, in: place)
        }) { try await $0.quits() }
    }
}

@MainActor let theRest: [Scene] = [
    Scene(name: "escape-at-a-question-in-the-panel", start: "The account Work is connected, and the panel is open.",
          app: { try await Bench(accounts: ["Work"], in: $0) }, before: { try await $0.pressesBatteries() }) {
        try await $0.asks(.rename(try $0.account("Work")), "Rename…")
        try await $0.pressesEscape(in: .panel)
        try await $0.pressesEscape(in: .panel)
    },
    Scene(name: "escape-at-a-question-under-a-sign-in", start: "The account Work is connected, the panel is open, and it asks for Work's new name. A sign-in over a question can only come from Health's Add Account….",
          app: { try await Bench(accounts: ["Work"], in: $0) }, before: {
        try await $0.pressesBatteries()
        try await $0.asks(.rename(try $0.account("Work")), "Rename…")
    }) { bench in
        try await bench.happens("Health's Add Account… begins an add.", until: "naming") { bench.flow(of: "Health").beginAddFlow() }
        for _ in 0..<3 { try await bench.pressesEscape(in: .panel) }
    },
    Scene(name: "escape-at-a-question-over-the-sheet", start: "The account Work is connected. Settings is open with the form on its sheet, and the panel is open over it.",
          app: { try await Bench(accounts: ["Work"], in: $0) }, before: {
        try await $0.opensSettings()
        try await $0.pressesAdd(in: .settings)
        try await $0.pressesBatteries()
    }) {
        try await $0.asks(.rename(try $0.account("Work")), "Rename…")
        try await $0.pressesEscape(in: .panel)
        try await $0.pressesEscape(in: .panel)
    },
    Scene(name: "panel-over-the-sheet-handback", start: "The list is empty. A sign-in on Settings' sheet waits for the browser, and the panel is open over it.", before: {
        try await $0.opensSettings()
        try await Step.browser.comes(to: $0, in: .sheet)
        try await $0.pressesBatteries()
    }) { try await $0.deniesInBrowser() },
    Scene(name: "panel-over-the-sheet-out-of-time", start: "The list is empty. A sign-in on Settings' sheet waits for the browser, and the panel is open over it.", before: {
        try await $0.opensSettings()
        try await Step.browser.comes(to: $0, in: .sheet)
        try await $0.pressesBatteries()
    }) {
        try await $0.passes(.seconds(600), "Ten minutes pass, and nobody is at the browser.", until: "failed")
        try await $0.comesBack(to: .sheet)
    },
    Scene(name: "uninstall-has-settings-and-the-panel-the-sign-in", start: "The list is empty. Settings is open with Uninstall's question on it, and the panel is open.", before: {
        try await $0.opensSettings()
        try await $0.uninstallIs(.confirmation, "He presses Uninstall QotaFolio… on Settings.")
        try await $0.pressesBatteries()
    }) {
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.clicksInAnotherApp()
        try await $0.approvesInBrowser()
        try await $0.uninstallIs(.idle, "He cancels Uninstall's question.")
        try await $0.finishes()
    },
    Scene(name: "uninstall-asks-while-the-sheet-is-up", start: "The list is empty. A sign-in on Settings' sheet waits for the browser, and the panel was never opened. A sheet covers Uninstall's button, so the scenario sets its state.", before: {
        try await $0.opensSettings()
        try await Step.browser.comes(to: $0, in: .sheet)
    }) {
        try await $0.uninstallIs(.confirmation, "Uninstall asks its question.")
        try await $0.deniesInBrowser()
        try await $0.pressesBatteries()
    },
    Scene(name: "stage-panel-takes-no-keyboard", start: "The stage has switched off the panel's keyboard. " + "The list is empty, and Settings was never opened.",
          app: { try await Bench(keyboard: false, in: $0) }) {
        try await $0.pressesBatteries()
        try await Step.browser.comes(to: $0, in: .panel)
        try await $0.deniesInBrowser()
        try await $0.presses("Start over", AXIdentifiers.browserRetry, in: .panel, until: "starting")
        try await $0.pageOpens()
        try await $0.pressesBatteries()
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    // The app opens the panel in the middle only while macOS hides the batteries, so he has none to press. The shortcut puts
    // the panel away, by the call that is here.
    Scene(name: "panel-with-the-batteries-refused-by-macos", start: "The list is empty. macOS did not put the batteries on the menu bar, so the panel opens under its middle.",
          before: { $0.batteriesAre.now = .hiddenByMenuBarSettings }) { bench in
        try await bench.happens("He opens QotaFolio a second time, which shows the panel.") { bench.controller.showUnanchored(from: bench.batteries) }
        try await Step.browser.comes(to: bench, in: .panel)
        try await bench.happens("He presses the panel's shortcut.") { bench.controller.hide(reason: .statusItemToggle) }
        try await bench.approvesInBrowser()
    },
]
