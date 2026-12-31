import AppKit
import Kit
@testable import QotaFolioKit
import SwiftUI

// What happens on the bench of tools/signin-places: what a person presses, types, clicks and closes, what the provider and
// the Keychain answer, and the time that passes. Each writes down that it happened, does it through the app's own views,
// monitors and sign-in flows, and waits until the app is at rest.

struct NotDone: Error, CustomStringConvertible {
    let description: String
    init(_ what: String) { description = what }
}

extension Bench {
    // MARK: - Rest

    /// Returns once nothing more comes of what happened: the step is the one named, and twelve looks in a row found no
    /// new call. `step` is the step's own description, or "none".
    ///
    /// At each look the controllers go first and the views are laid out after them.
    func rest(at step: String? = nil) async throws {
        let end = ContinuousClock.now + .seconds(20)
        var (last, still) = (-1, 0)
        while still < 12 {
            guard ContinuousClock.now < end else { throw NotDone("the step \(step ?? "") never came: it is \(stepNow)") }
            var before: AccountFlowPhase?
            repeat {
                before = coordinator.activeFlow
                for _ in 0..<4 { await Task.yield() }
            } while coordinator.activeFlow != before
            panel?.contentView?.layoutSubtreeIfNeeded()
            settings?.contentView?.layoutSubtreeIfNeeded()
            settleSheet()
            sheet?.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(2))
            still = record.count == last && (step == nil || step == stepNow) ? still + 1 : 0
            last = record.count
        }
    }

    var stepNow: String { coordinator.activeFlow?.description ?? "none" }

    /// Writes down what happens, does it, waits for rest and says how things stand.
    func happens(_ what: String, until step: String? = nil, _ does: () async throws -> Void) async throws {
        record.happens(what)
        try await does()
        try await rest(at: step)
        record.settle()
        settleUpdate()
        record.stands("the step: \(stepNow). The panel: \(panelIsShown ? "shown, and draws \(try drawn(in: .panel))" : "away"). "
            + "Settings: \(settings == nil ? "never opened" : settingsAreOpen ? "open" : "closed"). "
            + "The sheet: \(sheet != nil ? "up, and draws \(try drawn(in: .sheet))" : asksForSheet != nil ? "asked for" : "not asked for").")
    }

    // MARK: - Reading and pressing what a place draws

    private func window(_ place: Place) throws -> NSWindow {
        switch place {
        case .panel: if panelIsShown, let panel { return panel }
        case .sheet: if let sheet { return sheet }
        case .settings: if settingsAreOpen, let settings { return settings }
        }
        throw NotDone("\(place.rawValue) is not there")
    }

    /// The elements as VoiceOver would read them, from the top. SwiftUI's own type for one keeps to no protocol.
    func elements(under element: AnyObject) -> [AnyObject] {
        let children: [Any]? = element.accessibilityChildren?() ?? nil
        return [element] + (children ?? []).flatMap { elements(under: $0 as AnyObject) }
    }

    func elements(_ place: Place) throws -> [AnyObject] { elements(under: try window(place).contentView!) }

    func identifier(_ element: AnyObject) -> String { (element.accessibilityIdentifier?() ?? nil) ?? "" }
    func label(_ element: AnyObject) -> String { (element.accessibilityLabel?() ?? nil) ?? "" }

    /// What a place draws, by the heading of its step or by what else is there.
    private func drawn(in place: Place) throws -> String {
        let elements = try elements(place), ids = elements.map(identifier)
        let headings = [AXIdentifiers.authHeading, AXIdentifiers.browserStatus, AXIdentifiers.authError]
        if let heading = elements.first(where: { headings.contains(identifier($0)) }) {
            let typed = try field(in: place).map { ", its name \($0.stringValue.isEmpty ? "empty" : $0.stringValue)" } ?? ""
            return "'\(label(heading))'\(typed)"
        }
        if ids.contains(AXIdentifiers.accountPrompt) || ids.contains(AXIdentifiers.renameField) { return "a question about an account" }
        if ids.contains(AXIdentifiers.accountList) { return "the accounts" }
        if elements.contains(where: { label($0).hasPrefix("Add your first account") }) { return "that there is no account" }
        if elements.contains(where: { label($0).hasPrefix("No visible accounts") }) { return "that no account is visible" }
        if elements.contains(where: { label($0).hasPrefix("Account list unavailable") }) { return "that the list cannot be read" }
        return "something else: \(elements.map(label).filter { !$0.isEmpty }.prefix(4))"
    }

    /// Presses the first element with this identifier or, where a control has none of its own, with this label.
    private func press(_ id: String, in place: Place) throws {
        guard let element = try elements(place).first(where: { identifier($0) == id || label($0) == id }) else { throw NotDone("\(id) is not in \(place.rawValue)") }
        guard element.accessibilityPerformPress?() == true else { throw NotDone("\(id) in \(place.rawValue) did not take the press") }
    }

    func views(under view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    func field(in place: Place) throws -> NSTextField? {
        views(under: try window(place).contentView!).lazy.compactMap { $0 as? NSTextField }.first { $0.isEditable }
    }

    // MARK: - The person, in the panel and on Settings

    /// His click gives a place the keyboard, and the app is at rest again before what he clicked is pressed.
    private func turns(to place: Place) async throws {
        guard !keyboard.isIn(place) else { return }
        keyboard.place = place
        try await rest()
    }

    /// He was in the browser, or in another app, and clicks in the panel or on Settings, on nothing.
    func comesBack(to place: Place) async throws {
        try await happens("He comes back to \(place.rawValue) by himself.") {
            _ = try window(place)
            try await turns(to: place)
        }
    }

    /// A click on the batteries: the panel's monitor has it first, and then the button's own action.
    func pressesBatteries() async throws {
        try await happens("He presses the batteries.") {
            _ = here?.handler(mouse(in: bar))
            controller.togglePanel(relativeTo: batteries)
        }
    }

    func pressesAdd(in place: Place, until step: String = "naming") async throws {
        try await happens("He presses Add Account in \(place.rawValue).", until: step) {
            try await turns(to: place)
            try press(place == .settings ? AXIdentifiers.settingsAccountsAdd : AXIdentifiers.footerAddAccount, in: place)
        }
    }

    /// The card's Sign In…, on an account whose sign-in ended.
    func pressesSignIn(_ name: String) async throws {
        let id = try account(name)
        try await happens("He presses Sign In… on the card of \(name).", until: "starting") {
            try await turns(to: .panel)
            try press(AXIdentifiers.accountReauthenticate(id), in: .panel)
        }
    }

    /// Settings' menu is AppKit's and opens on screen, so what its item does is asked here.
    func choosesReconnect(_ name: String) async throws {
        let id = try account(name)
        try await happens("He chooses Reconnect… for \(name) on Settings.", until: "starting") {
            try await turns(to: .settings)
            _ = settingsFlow.beginReauth(id)
        }
    }

    func account(_ name: String) throws -> AccountID {
        guard let account = catalog.accounts.first(where: { $0.name == name }) else { throw NotDone("there is no account \(name)") }
        return account.id
    }

    func types(_ name: String, in place: Place) async throws {
        try await happens("He types the name \(name) in \(place.rawValue).") {
            guard let field = try field(in: place), let window = field.window else { throw NotDone("no field in \(place.rawValue)") }
            try await turns(to: place)
            window.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else { throw NotDone("the field does not take the keyboard") }
            editor.insertText(name, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func choosesChatGPT(in place: Place) async throws {
        try await happens("He chooses ChatGPT in \(place.rawValue).") {
            try await turns(to: place)
            guard let choice = try elements(place).first(where: { label($0) == "ChatGPT" }), choice.accessibilityPerformPress?() == true
            else { throw NotDone("ChatGPT did not take the press") }
        }
    }

    func continues(in place: Place, until step: String = "starting") async throws {
        try await happens("He presses Continue in \(place.rawValue).", until: step) {
            try await turns(to: place)
            try press(AXIdentifiers.authContinue, in: place)
        }
    }

    /// Any other button of a step, by the words on it.
    func presses(_ words: String, _ id: String, in place: Place, until step: String? = nil) async throws {
        try await happens("He presses \(words) in \(place.rawValue).", until: step) {
            try await turns(to: place)
            try press(id, in: place)
        }
    }

    /// Escape, with the keyboard in a window. The panel's monitor has it first, while there is one, and what it lets
    /// through goes to the window, whose button for Escape takes it.
    func pressesEscape(in place: Place) async throws {
        let window = try window(place)
        try await happens("He presses Escape in \(place.rawValue).") {
            try await turns(to: place)
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                       characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
            let controllers = controllerFlow.who
            controllerFlow.who = "the panel's Escape"
            let passed = here.map { $0.handler(key) } ?? key
            controllerFlow.who = controllers
            guard let left = passed else { return record.stands("the panel's monitor took the key") }
            let took = window.performKeyEquivalent(with: left)
            record.stands(took ? "a button of \(place.rawValue) took the key" : "nothing in \(place.rawValue) took the key")
        }
    }

    func mouse(in window: NSWindow, at point: NSPoint = NSPoint(x: 5, y: 5), _ button: NSEvent.EventType = .leftMouseDown) -> NSEvent {
        NSEvent.mouseEvent(with: button, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func clicksInAnotherApp() async throws {
        try await happens("He clicks in another app.") {
            keyboard.place = nil
            elsewhere?.handler(mouse(in: bar))
        }
    }

    /// A click in Settings, or in a window of QotaFolio's that is neither Settings nor the panel's.
    func clicksInAnotherWindow() async throws {
        let isSettings = settingsAreOpen
        let window = isSettings ? settings! : NSWindow(contentRect: NSRect(x: 0, y: 0, width: 90, height: 90), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        try await happens("He clicks in \(isSettings ? "Settings' window" : "another window of QotaFolio").") {
            keyboard.place = isSettings ? .settings : nil
            guard let here, here.handler(mouse(in: window)) != nil else { return record.stands("no monitor let the click through") }
        }
    }

    /// Mission Control, or a change of space: the system takes the panel away and asks nobody, and tells the window.
    func systemTakesPanel() async throws {
        try await happens("macOS takes the panel off the screen for Mission Control.") {
            panelIsGone()
            panel?.delegate?.windowDidChangeOcclusionState?(Notification(name: NSWindow.didChangeOcclusionStateNotification, object: panel))
        }
    }

    func opensSettings() async throws { try await happens("He opens Settings.") { presenter.present() } }

    func closesSettings() async throws {
        try await happens("He closes Settings.") {
            settingsAreOpen = false
            keyboard.place = nil
            settings?.close()
        }
    }

    /// SwiftUI writes "not shown" into the sheet's binding when a person closes the sheet past its buttons.
    func closesSheet() async throws { try await happens("SwiftUI says that the sheet was closed.") { asksForSheet?.wrappedValue = false } }

    func asks(_ question: AccountPrompt, _ words: String) async throws {
        try await happens("He chooses \(words) on a card.") { controller.accountPrompt.ask(question) }
    }

    func uninstallIs(_ state: UninstallPresentationState, _ words: String) async throws {
        try await happens(words) { uninstall.state = state }
    }

    // MARK: - The provider, the Keychain and the time

    func pageOpens() async throws {
        try await happens("The provider's page opens in the browser.", until: "waitingInBrowser(host: claude.ai)") { page.isReady() }
    }

    func codeComes(_ code: String = "ABCD-EFGH") async throws {
        try await happens("The provider gives a code.", until: "awaitingDeviceCode(userCode: \(code))") { servers.letCodesGo() }
    }

    func codesAreRefused(_ status: Int, retryAfter: String? = nil) async throws {
        try await happens("The provider refuses to give a code, with \(status).", until: "failed") {
            servers.refuseCodes(status, retryAfter: retryAfter)
            servers.letCodesGo()
        }
    }

    func approvesInBrowser() async throws {
        try await happens("He approves on Anthropic's page, and the page goes back to QotaFolio.", until: "exchanging") {
            page.hears(.authorized(code: SecretString("code")))
        }
    }

    func deniesInBrowser() async throws {
        try await happens("He refuses on Anthropic's page.", until: "failed") { page.hears(.denied) }
    }

    func approvesCode() async throws {
        try await happens("He types the code on ChatGPT's page and approves, and the next asking is told.", until: "exchanging") {
            servers.tells(.approved)
            clock.advance(by: .seconds(5))
        }
    }

    /// The time passes, and the next asking after the code gets this answer.
    func codeIsAskedAfter(_ answer: Servers.Asked, _ words: String, after time: Duration = .seconds(5), until step: String? = nil) async throws {
        try await happens(words, until: step) {
            let askings = servers.askings
            servers.tells(answer)
            clock.advance(by: time)
            try await waits { servers.askings > askings }
        }
    }

    func listenerStops() async throws {
        try await happens("macOS takes away the port that Anthropic's page goes back to, and nobody is at the browser.", until: "failed") { page.stopsListening() }
    }

    /// The provider gives the grant and says whose it is. The write waits at the Keychain.
    func grantComes(of key: String = "acct-new", until step: String = "storing") async throws {
        try await happens("The provider gives the sign-in, and says that it is \(key == "acct-new" ? "an account not in the list" : "Work's").", until: step) {
            identity.says(key)
            keychain.hold()
            servers.letExchangeGo()
        }
    }

    func signInIsSaved() async throws { try await happens("The Keychain has kept the sign-in.", until: "none") { keychain.letGo() } }

    func passes(_ time: Duration, _ words: String, until step: String) async throws {
        try await happens(words, until: step) { clock.advance(by: time) }
    }

    /// The quit's two first lines, in the order of `ProductionAppRuntime.beginOrdinaryTermination()`, which a tool cannot
    /// run. The write that the Keychain holds is kept while the quit waits.
    func quits() async throws {
        try await happens("He quits QotaFolio.") {
            let isSaving = coordinator.activeFlow == .storing
            record.call("runtime.beginOrdinaryShutdown()")
            let quit = Task { @MainActor in
                await coordinator.beginOrdinaryShutdown()
                controller.hide(reason: .termination)
            }
            if isSaving {
                try await rest()
                record.stands("the quit waits for the sign-in that is being saved, and the step is \(stepNow)")
                keychain.letGo()
            }
            await quit.value
        }
    }

    /// Ends the scenario's app, so that nothing of it is there while the next one plays.
    func ends() async {
        keychain.letGo()
        coordinator.cancelActiveFlow()
        await coordinator.beginOrdinaryShutdown()
        for window in [panel, settings, sheet] { window?.contentView = nil }
    }
}
