import AppKit
import Kit
@testable import QotaFolioKit

// What a person does to an account on the bench of tools/signin-places, from each place that offers it: a card's menu,
// VoiceOver's actions on a card of one line, a row of Settings and the panel's two questions. The files that these scenarios
// write also hold what VoiceOver finds and what each menu lists, so that a change of the panel's or Settings' views shows
// there what it did to both.

extension Bench {
    /// Writes down what happens, does it, waits for rest and says how things stand, the list and the panel's question too.
    private func did(_ what: String, _ does: () async throws -> Void) async throws {
        try await happens(what) { try await does() }
        writeList()
    }

    private func writeList() {
        let names = catalog.accounts.map { $0.name + (visibility.isVisible($0.id) ? "" : " (hidden)") }
        let question = switch controller.accountPrompt.prompt {
        case .rename: "rename"
        case .remove: "remove"
        case nil: "nothing"
        }
        record.stands("list: \(names) \(catalog.loadState) asks=\(question) refusal=\(controller.accountPrompt.refusalReason ?? "none")")
    }

    /// Writes down everything that VoiceOver finds in a place, and every menu of it.
    fileprivate func looks(at place: Place) async throws {
        try await did("looks at \(place.rawValue)") {}
        try writeElements(of: place)
        try writeMenus(of: place)
    }

    /// Chooses an item of an account's menu. The menus are counted from the first account that the place shows.
    fileprivate func chooses(_ title: String, inMenu number: Int, of place: Place) async throws {
        try await did("chooses \(title) in menu \(number) of \(place.rawValue)") {
            let menus = try menus(in: place).filter { $0.items.contains { $0.title == "Rename…" } }
            guard menus.indices.contains(number), let item = menus[number].items.firstIndex(where: { $0.title == title }) else {
                throw NotDone("there is no \(title) in menu \(number) of \(menus.count)")
            }
            guard menus[number].items[item].isEnabled else { return record.stands("it is dimmed") }
            menus[number].performActionForItem(at: item)
        }
    }

    /// Does one of VoiceOver's actions on an account's card.
    fileprivate func voiceOverDoes(_ title: String, on name: String) async throws {
        try await did("VoiceOver does \(title) on \(name)") {
            let card = try elements(.panel).filter { named(identifier($0)).contains("<\(name)>") }
            guard let action = card.flatMap(customActions).first(where: { $0.name == title }) else { return record.stands("there is no such action") }
            guard action.handler?() == true else { throw NotDone("\(title) on \(name) was not taken") }
        }
    }

    /// Presses the first element with this identifier or, where a control has none of its own, with this label.
    fileprivate func presses(_ words: String, _ control: String, in place: Place) async throws {
        try await did("presses \(words)") {
            guard let element = try elements(place).first(where: { identifier($0) == control || label($0) == control }) else { throw NotDone("no \(words)") }
            guard isEnabled(element) else { return record.stands("it is dimmed") }
            guard element.accessibilityPerformPress?() == true else { throw NotDone("\(words) did not take the press") }
        }
    }

    /// Flips the Show switch of an account's row. A switch takes no press of VoiceOver's from inside the app, so it is clicked.
    fileprivate func flipsTheSwitch(of name: String) async throws {
        try await did("flips the switch of \(name)") {
            let switches = views(under: settings!.contentView!).compactMap { $0 as? NSSwitch }
                .sorted { $0.convert(NSPoint.zero, to: nil).y > $1.convert(NSPoint.zero, to: nil).y }
            guard switches.count == catalog.accounts.count, let row = catalog.accounts.firstIndex(where: { $0.name == name }) else {
                throw NotDone("\(switches.count) switches, and none is known to be \(name)'s")
            }
            guard switches[row].isEnabled else { return record.stands("it is dimmed") }
            switches[row].performClick(nil)
        }
    }

    /// Presses Remove in the panel's question, and writes what the panel then draws in that same turn of the main loop. In the next
    /// one the app shows a hidden account, when the removal left no account shown.
    fileprivate func removesAndLooksAtOnce() async throws {
        try await did("presses Remove") {
            guard let remove = try elements(.panel).first(where: { identifier($0) == AXIdentifiers.removeConfirm }) else { throw NotDone("no Remove") }
            guard remove.accessibilityPerformPress?() == true else { throw NotDone("Remove did not take the press") }
            panel!.contentView!.layoutSubtreeIfNeeded()
            record.stands("the panel, before the app's next turn:")
            try writeElements(of: .panel)
        }
    }

    fileprivate func typesOverTheName(_ text: String) async throws {
        try await did("types \(text) over the name") {
            guard let field = try field(in: .panel) else { throw NotDone("the panel has no field") }
            field.window!.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else { throw NotDone("the field does not take the keyboard") }
            editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        }
    }

    /// The list's file is closed, and the next change of the list cannot be kept.
    fileprivate func listBreaks() async throws {
        try await happens("the list breaks") { try recorder!.close() }
    }

    fileprivate func listIsWritten() async throws {
        try await happens("written") { await catalog.drainPendingCommits() }
        writeList()
    }
}

private let connected = "The accounts Work, Home, which is hidden, Spare, whose sign-in ended, and Last. "
private let away = "The panel is away, and Settings was never opened."
/// The scenario closes account changes itself, and no line of the file says so.
private let quit = " Once the first window is open, the app is quitting."
@MainActor private func four(_ scratch: URL) async throws -> Bench {
    try await Bench(accounts: ["Work", "Home", "Spare", "Last"], ended: ["Spare"], hidden: ["Home"], in: scratch)
}

/// What a person does to an account, and what each place offers for it.
@MainActor let accountActions: [Scene] = [
    Scene(name: "accounts-moved-renamed-and-removed-from-a-cards-menu", start: connected + away, app: four) {
        try await $0.pressesBatteries()
        try await $0.looks(at: .panel)
        try $0.writeMenusUnderARightClick()
        try await $0.chooses("Move Up", inMenu: 2, of: .panel)
        try await $0.chooses("Move to Top", inMenu: 2, of: .panel)
        try await $0.chooses("Move Down", inMenu: 0, of: .panel)
        try await $0.chooses("Move Up", inMenu: 0, of: .panel)
        try await $0.chooses("Rename…", inMenu: 0, of: .panel)
        try $0.writeElements(of: .panel)
        for name in ["   ", " Office "] {
            try await $0.typesOverTheName(name)
            try $0.writeElements(of: .panel)
        }
        try await $0.presses("Save", AXIdentifiers.renameSave, in: .panel)
        try await $0.chooses("Rename…", inMenu: 0, of: .panel)
        try await $0.presses("Save with the same name", AXIdentifiers.renameSave, in: .panel)
        try await $0.chooses("Remove Account", inMenu: 1, of: .panel)
        try $0.writeElements(of: .panel)
        try await $0.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try await $0.chooses("Remove Account", inMenu: 1, of: .panel)
        try await $0.presses("Remove", AXIdentifiers.removeConfirm, in: .panel)
        try await $0.chooses("Reconnect…", inMenu: 0, of: .panel)
    },
    Scene(name: "accounts-moved-renamed-and-removed-by-voiceover-on-a-line", start: connected + "Compact Cards is on, so a card is one line and draws no menu. " + away,
          app: four, before: { $0.density.density = .compact }) {
        try await $0.pressesBatteries()
        try await $0.looks(at: .panel)
        try $0.writeMenusUnderARightClick()
        try await $0.voiceOverDoes("Move Up", on: "Last")
        try await $0.voiceOverDoes("Move to Top", on: "Last")
        try await $0.voiceOverDoes("Move Down", on: "Last")
        try await $0.voiceOverDoes("Move Up", on: "Work")
        try await $0.voiceOverDoes("Rename…", on: "Last")
        try await $0.typesOverTheName("Office")
        try await $0.presses("Save", AXIdentifiers.renameSave, in: .panel)
        try await $0.voiceOverDoes("Remove Account", on: "Office")
        try await $0.presses("Remove", AXIdentifiers.removeConfirm, in: .panel)
        try await $0.voiceOverDoes("Reconnect…", on: "Work")
    },
    Scene(name: "accounts-the-only-one-shown-removed-in-the-panel", start: "The accounts Work and Home are connected. " + away,
          app: { try await Bench(accounts: ["Work", "Home"], in: $0) }) {
        try await $0.opensSettings()
        try await $0.flipsTheSwitch(of: "Home")
        try await $0.closesSettings()
        try await $0.pressesBatteries()
        try await $0.looks(at: .panel)
        try await $0.chooses("Remove Account", inMenu: 0, of: .panel)
        try await $0.removesAndLooksAtOnce()
        try await $0.looks(at: .panel)
    },
    Scene(name: "accounts-reconnected-and-removed-in-the-panel-while-the-app-quits", start: connected + away + quit, app: four) {
        try await $0.pressesBatteries()
        await $0.coordinator.beginOrdinaryShutdown()
        try await $0.chooses("Reconnect…", inMenu: 0, of: .panel)
        try $0.writeElements(of: .panel)
        try await $0.presses("Sign In…", "Sign In… for Spare", in: .panel)
        try $0.writeElements(of: .panel)
        try await $0.chooses("Remove Account", inMenu: 0, of: .panel)
        try await $0.presses("Remove", AXIdentifiers.removeConfirm, in: .panel)
        try $0.writeElements(of: .panel)
        try await $0.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try $0.writeElements(of: .panel)
        try await $0.presses("+", AXIdentifiers.footerAddAccount, in: .panel)
    },
    Scene(name: "accounts-looked-at-while-settings-signs-in", start: connected + away + " Settings puts the panel away, and what the panel then draws is read as the app keeps it.", app: four) {
        try await $0.pressesBatteries()
        try await $0.opensSettings()
        try await $0.pressesAdd(in: .settings)
        try await $0.looks(at: .panel)
        try await $0.looks(at: .settings)
    },
    Scene(name: "accounts-renamed-in-the-panel-as-the-list-breaks", start: connected + away, app: four) {
        try await $0.pressesBatteries()
        try await $0.chooses("Rename…", inMenu: 0, of: .panel)
        try await $0.typesOverTheName("Office")
        try await $0.listBreaks()
        try await $0.presses("Save", AXIdentifiers.renameSave, in: .panel)
        try await $0.listIsWritten()
        try $0.writeElements(of: .panel)
    },
    Scene(name: "accounts-moved-hidden-and-reconnected-from-a-row", start: connected + away, app: four) {
        try await $0.opensSettings()
        try await $0.looks(at: .settings)
        try await $0.presses("the arrow", "Move Last up", in: .settings)
        try await $0.presses("the arrow", "Move Last down", in: .settings)
        try await $0.presses("the arrow", "Move Work down", in: .settings)
        try await $0.presses("the arrow of the first", "Move Home up", in: .settings)
        try await $0.chooses("Move to Top", inMenu: 2, of: .settings)
        try await $0.flipsTheSwitch(of: "Work")
        try await $0.flipsTheSwitch(of: "Last")
        try await $0.looks(at: .settings)
        try await $0.flipsTheSwitch(of: "Spare")
        try await $0.flipsTheSwitch(of: "Home")
        try await $0.looks(at: .settings)
        try await $0.chooses("Reconnect…", inMenu: 1, of: .settings)
        try await $0.looks(at: .settings)
    },
    Scene(name: "accounts-reconnected-and-added-on-settings-while-the-app-quits", start: connected + away + quit, app: four) {
        try await $0.opensSettings()
        await $0.coordinator.beginOrdinaryShutdown()
        try await $0.chooses("Reconnect…", inMenu: 1, of: .settings)
        try await $0.looks(at: .settings)
        try await $0.presses("Add", AXIdentifiers.settingsAccountsAdd, in: .settings)
    },
    Scene(name: "accounts-moved-on-settings-as-the-list-breaks", start: connected + away, app: four) {
        try await $0.opensSettings()
        try await $0.listBreaks()
        try await $0.presses("the arrow", "Move Last up", in: .settings)
        try await $0.listIsWritten()
        try await $0.looks(at: .settings)
    },
    Scene(name: "accounts-looked-at-on-a-full-list", start: "Twenty accounts are connected, which is as many as the list holds. " + away,
          app: { try await Bench(accounts: (1...20).map { "Account \($0)" }, in: $0) }) {
        try await $0.pressesBatteries()
        try $0.writeElements(of: .panel)
        try await $0.opensSettings()
        try await $0.looks(at: .settings)
    },
    Scene(name: "accounts-looked-at-on-an-empty-list", start: "The list is empty, the panel is away, and Settings was never opened.") {
        try await $0.pressesBatteries()
        try await $0.looks(at: .panel)
        try await $0.opensSettings()
        try await $0.looks(at: .settings)
    },
]
