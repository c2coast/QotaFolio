import AppKit
import Kit
@testable import QotaFolioKit
import SwiftUI

// What the accessibility tree and a filled menu hold, read on the bench of tools/signin-places and written down: each
// element that VoiceOver finds in a place, with its actions, and each item of each menu. It reads them from the app's own
// views. It cannot open a menu, draw one or hear VoiceOver speak, so how a menu looks and what is said aloud of an element
// are not here.

extension Bench {
    /// What a place draws, whether it is on screen or away: the app keeps the panel's views while the panel is away.
    private func content(of place: Place) throws -> NSView {
        let window: NSWindow? = switch place { case .panel: panel; case .settings: settings; case .sheet: sheet }
        guard let content = window?.contentView else { throw NotDone("\(place.rawValue) was never drawn") }
        return content
    }

    /// Every element of a place that has a word or an action, from the top.
    func writeElements(of place: Place) throws {
        for element in elements(under: try content(of: place)) {
            let role = (element.accessibilityRole?() ?? nil)?.rawValue ?? ""
            let actions = customActions(of: element).map(\.name)
            let id = words(of: element, #selector(NSAccessibilityProtocol.accessibilityIdentifier))
            let label = words(of: element, #selector(NSAccessibilityProtocol.accessibilityLabel))
            let title = words(of: element, #selector(NSAccessibilityProtocol.accessibilityTitle))
            let hint = words(of: element, #selector(NSAccessibilityProtocol.accessibilityHelp))
            let value = words(of: element, #selector(NSAccessibilityProtocol.accessibilityValue))
            let described = writesAll ? words(of: element, #selector(NSAccessibilityProtocol.accessibilityValueDescription)) : ""
            // The scrolling is the list's length and place, and no word of the app's.
            guard !role.contains("Scroll"), role != "AXValueIndicator", !(id + label + title + hint + value + described).isEmpty || !actions.isEmpty else { continue }
            record.stands("\(role) id=\(named(id)) label=\(label) title=\(title) hint=\(hint) value=\(value.prefix(writesAll ? .max : 160)) "
                + (described.isEmpty ? "" : "described=\(described) ")
                + "\(isEnabled(element) ? "on" : "DIM") actions=\(actions)")
        }
    }

    /// The actions that VoiceOver offers on an element, in the order that macOS hands them over.
    func customActions(of element: AnyObject) -> [NSAccessibilityCustomAction] { (element.accessibilityCustomActions?() ?? nil) ?? [] }

    func isEnabled(_ element: AnyObject) -> Bool { element.isAccessibilityEnabled?() ?? true }

    /// What an element answers to one of its accessibility methods. It is asked by selector, because SwiftUI's element gives an
    /// attributed string where the method is declared to give a plain one, and Swift's own call of the method then ends the tool.
    private func words(of element: AnyObject, _ method: Selector) -> String {
        guard element.responds(to: method), let answer = (element as? NSObject)?.perform(method)?.takeUnretainedValue() else { return "" }
        return (answer as? NSAttributedString)?.string ?? "\(answer)"
    }

    /// An identifier with the account's name for its id, which is another at each run.
    func named(_ identifier: String) -> String {
        catalog.accounts.reduce(identifier) { $0.replacingOccurrences(of: $1.id.rawValue, with: "<\($1.name)>", options: .caseInsensitive) }
    }

    // MARK: - Menus

    /// The menu of each pop-up button of a place, filled and not opened.
    func menus(in place: Place) throws -> [NSMenu] {
        try views(under: try content(of: place)).compactMap { view in
            guard let button = view as? NSPopUpButton, let menu = button.menu, let cell = button.cell else { return nil }
            // SwiftUI fills a menu only when the cell says that it is about to show it, which it says to the menu's delegate, and
            // NSMenu's `update()` and the button's `willOpenMenu` leave it empty. So the bench says it, by the selector's name,
            // because no header declares the method.
            let willShow = NSSelectorFromString("popUpButtonCell:willShowMenu:")
            if let filler = menu.delegate as? NSObject, filler.responds(to: willShow) { filler.perform(willShow, with: cell, with: menu) }
            guard !menu.items.isEmpty else { throw NotDone("a menu of \(place.rawValue) did not fill") }
            return menu
        }
    }

    func writeMenus(of place: Place) throws {
        for (number, menu) in try menus(in: place).enumerated() {
            record.stands("menu \(number)")
            write(menu)
        }
    }

    /// The menu that a right-click on each card brings, asked of the view under the click as macOS asks it.
    func writeMenusUnderARightClick() throws {
        let content = try content(of: .panel)
        for card in elements(under: content) where identifier(card).hasSuffix(".summary") {
            let frame: NSRect = card.accessibilityFrame?() ?? .zero
            let point = content.window!.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            let click = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: content.window!.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            var under = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
            var menu: NSMenu?
            while let view = under, menu == nil { (menu, under) = (view.menu(for: click), view.superview) }
            record.stands("right-click on \(named(identifier(card))): \(menu == nil ? "no menu" : "")")
            if let menu { write(menu) }
        }
    }

    func write(_ menu: NSMenu) {
        for item in menu.items {
            guard !item.isSeparatorItem else { record.stands("  menu ----"); continue }
            let title = "'\(item.title)'" + (item.attributedTitle.map { " attributed=\($0.string)" } ?? "")
            let image = item.image.map { "\(String(describing: $0.accessibilityDescription)) \($0.name() ?? "") \(symbol(of: $0))" } ?? "none"
            record.stands("  menu \(title) image=\(image) \(item.isEnabled ? "on" : "DIM") key=\(item.keyEquivalent) "
                + "id=\(named(item.accessibilityIdentifier())) tip=\(item.toolTip ?? "")\(writesAll && item.state == .on ? " checked" : "")")
        }
    }

    /// The name of the SF Symbol that an image was made from. NSImage has no property for it: `name()` is nil for a symbol,
    /// and `accessibilityDescription` is a word such as "home" for `arrow.up.to.line`. So it is read from the text that
    /// describes the image to a debugger.
    private func symbol(of image: NSImage) -> String {
        image.debugDescription.firstMatch(of: /symbol = ([^,> ]+)/).map { String($0.1) } ?? "no symbol"
    }
}
