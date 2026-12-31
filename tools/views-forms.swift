import AppKit
import Kit
@testable import QotaFolioKit
import SwiftUI

// The forms of the panel's picture, which the flags of tools/views ask for, and the pictures of the menu bar's batteries
// alone. A form is one of the app's own states or screens, reached as the app reaches it.

/// How the panel is drawn. A form that nobody asked for draws the panel as it opens on a new Mac with room for all of it.
struct PanelForm {
    var density = CardDensity.regular
    /// The card that is open, counted from one.
    var opened: Int?
    /// How much room the slab has between the menu bar and the Dock, in points, on a screen that is drawn to its end.
    var room: Double?
    /// Whether macOS shows no batteries, so that the panel says so above everything and hangs from none.
    var batteriesAreHidden = false
    /// Whether the first card's sign-in vanished while the app ran.
    var setupIsBroken = false

    static let flags = "--compact, --open, --room, --batteries-hidden and --broken-setup"

    /// The screen that the picture shows from its top to its end. Without one the picture ends a little below the slab. The row
    /// about hidden batteries can make the slab higher than its window, so there the window's place counts too.
    @MainActor var screen: ScreenWithADock? { room.map(ScreenWithADock.init) ?? (batteriesAreHidden ? .usual : nil) }

    /// What the picture is called. The panel as it opens on a new Mac is `panel`, which README.md shows.
    var name: String {
        "panel" + (density == .compact ? "-compact" : "") + (batteriesAreHidden ? "-batteries-hidden" : "") + (setupIsBroken ? "-broken-setup" : "")
            + (opened.map { "-open-\($0)" } ?? "") + (room.map { "-room-\($0.formatted(.number.grouping(.never)))" } ?? "")
    }

    init() {}

    /// Takes the panel's flags out of the arguments, wherever they stand.
    init(from arguments: inout [String]) throws {
        func has(_ flag: String) -> Bool {
            guard let at = arguments.firstIndex(of: flag) else { return false }
            arguments.remove(at: at)
            return true
        }
        func number(_ flag: String, _ takes: String) throws -> Int? {
            guard let at = arguments.firstIndex(of: flag) else { return nil }
            guard arguments.indices.contains(at + 1), let n = Int(arguments[at + 1]), n > 0 else { throw Usage(says: "\(flag) takes \(takes)") }
            arguments.removeSubrange(at...(at + 1))
            return n
        }
        if has("--compact") { density = .compact }
        opened = try number("--open", "a card's number, from 1")
        room = try number("--room", "the height that the slab may have, in points").map(Double.init)
        batteriesAreHidden = has("--batteries-hidden")
        setupIsBroken = has("--broken-setup")
        if let unknown = arguments.first(where: { $0.hasPrefix("--") }) { throw Usage(says: "there is no flag \(unknown)") }
        if name != PanelForm().name, arguments.first != PictureSet.panel.rawValue { throw Usage(says: "\(Self.flags) are for the set panel") }
    }
}

/// A screen with a Dock, on which the panel's slab has this much room: from 6 points under the menu bar to 8 above the Dock,
/// as the app works it out.
@MainActor struct ScreenWithADock {
    let room: Double
    static let dock = 70.0
    /// The desktop of the other pictures, 900 points high.
    static let usual = ScreenWithADock(room: Desktop.size.height - Desktop.menuBar - PanelLayout.anchorGap - 8 - dock)

    /// What macOS leaves the apps, between the menu bar and the Dock.
    private var visible: NSRect { NSRect(x: 0, y: 0, width: Desktop.size.width, height: PanelLayout.anchorGap + room + 8) }
    var height: Double { Desktop.menuBar + visible.height + Self.dock }

    /// Puts the window where the app puts the panel, by the app's own function, under the batteries or, where macOS shows
    /// none, under the middle of the menu bar, and then has it be on screen, as far as AppKit asks the window.
    ///
    /// SwiftUI makes the window as high as its content at the least, once the window is up. AppKit then keeps the top of a
    /// window that is on screen, and the bottom of one that is not.
    func show(_ window: UnseenPanel, underBatteries: Bool) {
        let asked = class_getInstanceMethod(NSScreen.self, #selector(getter: NSScreen.visibleFrame))!
        let answer: @convention(block) (AnyObject) -> NSRect = { [visible] _ in visible }
        let macs = method_setImplementation(asked, imp_implementationWithBlock(answer))
        defer { method_setImplementation(asked, macs) }
        let button = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 130, height: Desktop.menuBar))
        let bar = NSWindow(contentRect: NSRect(x: 700, y: visible.maxY, width: 130, height: Desktop.menuBar), styleMask: .borderless,
                           backing: .buffered, defer: false)
        bar.isReleasedWhenClosed = false
        bar.contentView = button
        let panel = MenuBarPanel()
        PanelMac.live.place(panel, underBatteries ? button : nil)
        window.setFrame(panel.frame, display: true)
        window.isSaidToBeVisible = true
    }

    /// How far the window's bottom is above the bottom of the screen.
    func bottom(of window: NSWindow) -> Double { window.frame.minY + Self.dock }

    /// The Dock's part of the screen, which the panel lies over. Where the Dock hides, the screen ends at its top.
    func dockLayer(width: Double) -> CALayer {
        let dock = CALayer()
        dock.frame = CGRect(x: 0, y: 0, width: width, height: Self.dock)
        dock.backgroundColor = .black
        dock.opacity = 0.5
        return dock
    }
}

/// A question of the panel about an account, with what was typed over the name and why its button did nothing.
struct Question {
    let name: String
    let prompt: AccountPrompt
    var typed: String?
    var refusal: String?

    /// The refusals are the app's sentences: a name that the list did not take, and a removal pressed while the app quits.
    static func all(about account: AccountID) -> [Question] {
        [
            Question(name: "rename", prompt: .rename(account)), Question(name: "remove", prompt: .remove(account)),
            Question(name: "rename-empty", prompt: .rename(account), typed: ""),
            Question(name: "rename-refused", prompt: .rename(account), typed: "Office", refusal: AccountActionWords.notRenamed(listIsUnreadable: false)),
            Question(name: "remove-refused", prompt: .remove(account), refusal: accountRemovalRefusalReason(.accountChangesAreClosed)),
        ]
    }
}

/// How the batteries are drawn alone. The item asks macOS for Increase Contrast and Differentiate Without Colour, and the
/// renderer is told, so the tool tells it.
enum StripForm: CaseIterable {
    case week, session, increaseContrast, withoutColour

    var name: String {
        switch self {
        case .week: "strip"
        case .session: "strip-session"
        case .increaseContrast: "strip-increase-contrast"
        case .withoutColour: "strip-without-colour"
        }
    }
}

/// The batteries over the part of the wallpaper that a menu bar lies on, whose own shade the tool does not draw.
@MainActor func paintStrip(_ strip: NSImage, dark: Bool, to file: URL) async throws -> Bool {
    let size = CGSize(width: strip.size.width + 40, height: Desktop.menuBar), batteries = CALayer()
    batteries.contents = strip.cgImage(forProposedRect: nil, context: nil, hints: nil)
    batteries.frame = CGRect(x: 20, y: (size.height - strip.size.height) / 2, width: strip.size.width, height: strip.size.height)
    return try await Paint.write([Desktop.layer(dark: dark, picture: size), batteries], size: size, to: file)
}

/// The panel over the wallpaper, under the menu bar's batteries, with `typed` in place of the text of its field.
@MainActor func paintPanel(_ launched: Launched, _ content: some View, form: PanelForm = PanelForm(), typed: String? = nil, dark: Bool, to file: URL) async throws -> Bool {
    let hosting = NSHostingController(rootView: content)
    let panel = UnseenPanel(content: hosting)
    panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let shadow = PanelLayout.shadowRoom, host = hosting.view, screen = form.screen
    if let screen {
        screen.show(panel, underBatteries: !form.batteriesAreHidden)
    } else {
        panel.setContentSize(NSSize(width: PanelLayout.windowWidth, height: PanelLayout.preferredMaxHeight + shadow.top + shadow.bottom))
    }
    host.layoutSubtreeIfNeeded()
    // A card measures itself after its first layout, and the slab's height follows.
    try await Task.sleep(for: .milliseconds(300))
    host.layoutSubtreeIfNeeded()
    if let typed {
        try type(typed, in: panel)
        // SwiftUI hears of the text on a later turn and AppKit then draws the window again. The layer must still be the window's.
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
    }
    removeScrollBars(in: host)

    let strip = launched.strip(dark: dark), side = 40.0, below = 49.0
    let barMargin = (Desktop.menuBar - strip.size.height) / 2
    let slabTop = barMargin + strip.size.height + PanelLayout.anchorGap
    let slab = host.fittingSize.height - shadow.top
    let size = CGSize(width: PanelLayout.width + 2 * side, height: screen?.height ?? (slabTop + slab + below).rounded(.up))
    let batteries = CALayer(), window = host.layer!
    batteries.contents = strip.cgImage(forProposedRect: nil, context: nil, hints: nil)
    batteries.frame = CGRect(x: (size.width - strip.size.width) / 2, y: size.height - barMargin - strip.size.height,
                             width: strip.size.width, height: strip.size.height)
    window.removeFromSuperlayer()
    window.anchorPoint = .zero
    window.position = CGPoint(x: side - shadow.side, y: screen?.bottom(of: panel) ?? size.height - slabTop + shadow.top - window.bounds.height)
    var layers = [try Desktop.layer(dark: dark, picture: size)]
    if let screen { layers.append(screen.dockLayer(width: size.width)) }
    if !form.batteriesAreHidden { layers.append(batteries) }
    return try await Paint.write(layers + [window], size: size, to: file)
}

/// Types over the text of the window's field, as a person does who has chosen all of it.
@MainActor private func type(_ text: String, in window: NSWindow) throws {
    func views(under view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    guard let field = views(under: window.contentView!).lazy.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) else { throw Usage(says: "the question has no field") }
    window.makeFirstResponder(field)
    guard let editor = field.currentEditor() as? NSTextView else { throw Usage(says: "the question's field does not take the keyboard") }
    editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
}
