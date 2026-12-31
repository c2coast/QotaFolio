import Foundation
import Kit
@testable import QotaFolioKit

/// One scenario of tools/signin-places: how things stand at its start, how the bench is brought there, whose calls are not
/// written down, and what happens then.
struct Scene {
    /// Its file, without the ending.
    let name: String
    let start: String
    var app: @MainActor (URL) async throws -> Bench = { try await Bench(in: $0) }
    var before: @MainActor (Bench) async throws -> Void = { _ in }
    let then: @MainActor (Bench) async throws -> Void
}

private let closed = "The list is empty, the panel is away, and Settings was never opened."
private let ended = "The sign-in of the account Work has ended. The panel is away, and Settings was never opened."
@MainActor private func work(_ scratch: URL) async throws -> Bench { try await Bench(accounts: ["Work"], ended: ["Work"], in: scratch) }

extension Bench {
    /// From the provider's answer to an account in the list.
    func finishes() async throws {
        try await grantComes()
        try await signInIsSaved()
    }

    /// Continue pressed on a form, for Anthropic or for ChatGPT, and the browser with the person.
    func signsIn(in place: Place, byCode: Bool = false) async throws {
        try await types("Personal", in: place)
        if byCode { try await choosesChatGPT(in: place) }
        try await continues(in: place)
        if byCode { try await codeComes() } else { try await pageOpens() }
    }
}

/// The sign-ins from their beginning to their end, in the panel, on Settings and from one to the other.
@MainActor let wholeSignIns: [Scene] = [
    Scene(name: "panel-add-by-browser", start: closed) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    Scene(name: "panel-add-by-code", start: "The account Home is connected, the panel is away, and Settings was never opened.", app: { try await Bench(accounts: ["Home"], in: $0) }) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel, byCode: true)
        try await $0.approvesCode()
        try await $0.finishes()
    },
    Scene(name: "panel-reconnect-from-a-card", start: ended, app: work) {
        try await $0.pressesBatteries()
        try await $0.pressesSignIn("Work")
        try await $0.pageOpens()
        try await $0.approvesInBrowser()
        try await $0.grantComes(of: "acct-0")
        try await $0.signInIsSaved()
    },
    Scene(name: "panel-reconnect-of-an-account-hidden-meanwhile", start: "The sign-in of the account Work has ended, and Home is connected. The panel is away, and Settings was never opened. Nothing in the app hides an account while the panel has a sign-in: the scenario does, to show that the word is taken and not said.",
          app: { try await Bench(accounts: ["Work", "Home"], ended: ["Work"], in: $0) }) { bench in
        try await bench.pressesBatteries()
        try await bench.pressesSignIn("Work")
        try await bench.pageOpens()
        try await bench.approvesInBrowser()
        try await bench.happens("The account Work is hidden.") { bench.visibility.setVisible(false, for: try bench.account("Work")) }
        try await bench.grantComes(of: "acct-0")
        try await bench.signInIsSaved()
    },
    Scene(name: "settings-add-by-browser", start: closed) {
        try await $0.opensSettings()
        try await $0.pressesAdd(in: .settings)
        try await $0.signsIn(in: .sheet)
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    Scene(name: "settings-add-by-code", start: closed) {
        try await $0.opensSettings()
        try await $0.pressesAdd(in: .settings)
        try await $0.signsIn(in: .sheet, byCode: true)
        try await $0.approvesCode()
        try await $0.finishes()
    },
    Scene(name: "settings-reconnect-of-a-hidden-account", start: "The accounts Work, which is hidden, and Home are connected. The panel is away, and Settings was never opened.",
          app: { try await Bench(accounts: ["Work", "Home"], hidden: ["Work"], in: $0) }) {
        try await $0.opensSettings()
        try await $0.choosesReconnect("Work")
        try await $0.pageOpens()
        try await $0.approvesInBrowser()
        try await $0.grantComes(of: "acct-0")
        try await $0.signInIsSaved()
    },
    Scene(name: "panel-add-while-settings-is-open", start: closed) {
        try await $0.opensSettings()
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .sheet)
        try await $0.pressesBatteries()
        try await $0.approvesInBrowser()
        try await $0.finishes()
        try await $0.pressesBatteries()
    },
    Scene(name: "settings-opens-while-naming-in-the-panel", start: closed) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.types("Personal", in: .panel)
        try await $0.choosesChatGPT(in: .panel)
        try await $0.opensSettings()
        try await $0.signsIn(in: .sheet)
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    Scene(name: "panel-add-after-settings-was-closed", start: "The list is empty and the panel is away. Settings was opened once and closed.", before: {
        try await $0.opensSettings()
        try await $0.closesSettings()
    }) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    Scene(name: "settings-opens-again-while-the-panel-has-the-sign-in", start: "The list is empty. Settings was opened once and closed, and the panel shows the page that waits for the browser.", before: {
        try await $0.opensSettings()
        try await $0.closesSettings()
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
    }) {
        try await $0.opensSettings()
        try await $0.approvesInBrowser()
        try await $0.finishes()
    },
    Scene(name: "panel-closed-while-finishing-and-opened-after", start: closed) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.approvesInBrowser()
        try await $0.pressesBatteries()
        try await $0.finishes()
        try await $0.pressesBatteries()
    },
    Scene(name: "panel-closed-while-finishing-and-refused-after", start: "The account Work is connected, the panel is away, and Settings was never opened.", app: { try await Bench(accounts: ["Work"], in: $0) }) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.approvesInBrowser()
        try await $0.pressesBatteries()
        try await $0.grantComes(of: "acct-0", until: "failed")
        try await $0.pressesBatteries()
    },
    Scene(name: "panel-opens-the-browser-again-and-cancels", start: closed) {
        try await $0.pressesBatteries()
        try await $0.pressesAdd(in: .panel)
        try await $0.signsIn(in: .panel)
        try await $0.presses("Open browser again", AXIdentifiers.browserOpenAgain, in: .panel)
        try await $0.presses("Cancel", AXIdentifiers.authCancel, in: .panel, until: "none")
    },
    Scene(name: "panel-add-that-the-list-refuses", start: "The list holds twenty accounts and has no room, and the panel is open. The form can only come from Health's Add Account…, which nothing dims.",
          app: { try await Bench(accounts: (1...20).map { "Account \($0)" }, in: $0) }, before: { try await $0.pressesBatteries() }) { bench in
        try await bench.happens("Health's Add Account… begins an add.", until: "naming") { bench.flow(of: "Health").beginAddFlow() }
        try await bench.types("Personal", in: .panel)
        try await bench.continues(in: .panel, until: "naming")
    },
    Scene(name: "panel-add-over-a-list-that-cannot-be-read", start: "The account list could not be read, and the panel is open. The form can only come from Health's Add Account…, which nothing dims.",
          app: { try await Bench(readable: false, in: $0) }, before: { try await $0.pressesBatteries() }) { bench in
        try await bench.happens("Health's Add Account… begins an add.", until: "naming") { bench.flow(of: "Health").beginAddFlow() }
        try await bench.types("Personal", in: .panel)
        try await bench.continues(in: .panel, until: "naming")
        try await bench.pressesEscape(in: .panel)
    },
]

/// The browser handing back, each way a sign-in ends with nobody at the browser, and a flow that ends as another begins.
@MainActor let handbacks: [Scene] = [false, true].flatMap { onSettings in
    let place = onSettings ? "settings" : "panel"
    let begins: @MainActor (Bench, Bool) async throws -> Void = { bench, byCode in
        if onSettings {
            try await bench.opensSettings()
            try await bench.pressesAdd(in: .settings)
        } else {
            try await bench.pressesBatteries()
            try await bench.pressesAdd(in: .panel)
        }
        try await bench.signsIn(in: onSettings ? .sheet : .panel, byCode: byCode)
    }
    let shown = onSettings ? "Settings is open with the sheet, and the panel is away." : "The panel is open, and Settings was never opened."
    let waits = "The list is empty. A sign-in waits for the browser. " + shown
    let waitsForCode = "The list is empty. A sign-in waits for its code to be typed on ChatGPT's page. " + shown
    let time = "Ten minutes pass, and nobody is at the browser."
    let codeTime = "Fifteen minutes pass, and nobody is at the browser."
    let expects: Place = onSettings ? .sheet : .panel
    return [
        Scene(name: "\(place)-refusal-in-the-browser", start: waits, before: { try await begins($0, false) }) {
            try await $0.deniesInBrowser()
            try await $0.presses("Start over", AXIdentifiers.browserRetry, in: expects, until: "starting")
            try await $0.pageOpens()
            try await $0.deniesInBrowser()
            try await $0.presses("Dismiss", AXIdentifiers.authDismissFailure, in: expects, until: "none")
        },
        Scene(name: "\(place)-out-of-time-in-the-browser", start: waits, before: { try await begins($0, false) }) {
            try await $0.passes(.seconds(600), time, until: "failed")
        },
        Scene(name: "\(place)-out-of-time-with-a-code", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.passes(.seconds(900), codeTime, until: "failed")
            $0.servers.holdAgain()
            try await $0.presses("Get a new code", AXIdentifiers.deviceCodeGetNew, in: expects, until: "starting")
            try await $0.codeComes("JKLM-NPQR")
        },
        Scene(name: "\(place)-out-of-time-and-he-comes-back", start: waits, before: { try await begins($0, false) }) {
            try await $0.passes(.seconds(600), time, until: "failed")
            try await $0.comesBack(to: expects)
        },
        Scene(name: "\(place)-out-of-time-before-his-eyes", start: waits, before: { try await begins($0, false) }) {
            try await $0.comesBack(to: expects)
            try await $0.passes(.seconds(600), "Ten minutes pass, and he does not go to the browser again.", until: "failed")
        },
        Scene(name: "\(place)-failure-while-he-had-turned-away-and-he-comes-back", start: "The account Work is connected. A sign-in waits for the browser. " + shown,
              app: { try await Bench(accounts: ["Work"], in: $0) }, before: { try await begins($0, false) }) {
            try await $0.approvesInBrowser()
            try await $0.clicksInAnotherApp()
            try await $0.grantComes(of: "acct-0", until: "failed")
            try await $0.comesBack(to: expects)
            if !onSettings { for _ in 0..<2 { try await $0.pressesBatteries() } }
        },
        Scene(name: "\(place)-listener-stops", start: waits, before: { try await begins($0, false) }) {
            try await $0.listenerStops()
            try await $0.comesBack(to: expects)
        },
        Scene(name: "\(place)-network-goes-with-a-code", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.outOfReach, "The network goes away for a moment, and the next asking reaches nobody.")
            try await $0.approvesCode()
        },
        Scene(name: "\(place)-code-approved-while-the-mac-slept", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.outOfReach, "The Mac sleeps for five minutes. He types the code on his phone and approves. The Mac wakes, and the first asking comes before its Wi-Fi.", after: .seconds(300))
            try await $0.codeIsAskedAfter(.approved, "The Wi-Fi is there, and the next asking is told that he approved.", until: "exchanging")
        },
        Scene(name: "\(place)-code-approved-in-the-last-seconds", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.approved, "He types the code on ChatGPT's page and approves, and the time is up before the next asking.", after: .seconds(900), until: "exchanging")
        },
        Scene(name: "\(place)-code-asked-after-behind-someone-elses-page", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.someoneElsesPage, "The next asking is answered by a proxy with a page of its own. Nothing says that he typed the code.", until: "failed")
            try await $0.comesBack(to: expects)
        },
        Scene(name: "\(place)-provider-in-trouble-with-a-code", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.inTrouble, "ChatGPT's server is in trouble, nobody typed the code, and the next asking is answered with 500.")
            try await $0.passes(.seconds(900), codeTime, until: "failed")
            try await $0.comesBack(to: expects)
        },
        Scene(name: "\(place)-approved-code-in-an-answer-nobody-can-read", start: waitsForCode, before: { try await begins($0, true) }) {
            try await $0.codeIsAskedAfter(.approvedUnreadably, "He types the code on ChatGPT's page and approves, and the next asking is told so in an answer that QotaFolio cannot read.", until: "failed")
        },
        Scene(name: "\(place)-code-refused-for-a-while", start: "The list is empty. " + shown + " ChatGPT is chosen, and Continue was pressed.", before: { bench in
            try await begins(bench, true)
            try await bench.pressesEscape(in: expects)
            bench.servers.holdAgain()
            try await bench.pressesAdd(in: onSettings ? .settings : .panel)
            try await bench.types("Personal", in: expects)
            try await bench.choosesChatGPT(in: expects)
            try await bench.continues(in: expects)
        }) {
            try await $0.codesAreRefused(429, retryAfter: "300")
            if !onSettings {
                try await $0.pressesBatteries()
                try await $0.pressesBatteries()
            }
        },
        Scene(name: "\(place)-add-as-a-new-account", start: "The account Work is connected. " + shown + " A sign-in again to Work waits for the browser.",
              app: { try await Bench(accounts: ["Work"], ended: onSettings ? [] : ["Work"], in: $0) }, before: {
            if onSettings {
                try await $0.opensSettings()
                try await $0.choosesReconnect("Work")
            } else {
                try await $0.pressesBatteries()
                try await $0.pressesSignIn("Work")
            }
            try await $0.pageOpens()
        }) {
            try await $0.approvesInBrowser()
            try await $0.grantComes(until: "failed")
            try await $0.presses("Add as a new account", AXIdentifiers.authAddAnother, in: expects, until: "naming")
            $0.servers.holdAgain()
            try await $0.signsIn(in: expects)
        },
    ]
}
