import AppKit
import Kit
@testable import QotaFolioKit
import SwiftUI

// The forms of the panel's picture, which the flags of tools/views ask for, and the pictures of the menu bar's batteries
// alone. A form is one of the app's own states or screens, reached as the app reaches it.

/// How the panel is drawn. With no flag it draws the panel as it opens on a new Mac, on a screen with room for all of it.
struct PanelForm {
    var density = CardDensity.regular
    /// The card that is open, counted from one.
    var opened: Int?
    /// How much room the slab has between the menu bar and the Dock, in points, on a screen that is drawn to its end.
    var room: Double?
    /// Where on the menu bar the middle of the batteries is, in points from the screen's left, or nil for where the plain picture
    /// has them.
    var batteriesAt: Double?
    /// Whether macOS shows no batteries, so that the panel says so above everything and hangs from none.
    var batteriesAreHidden = false
    /// Whether the first card's sign-in vanished while the app ran.
    var setupIsBroken = false
    /// Whether nothing on the Mac is set up yet, so that the panel shows its first steps.
    var showsFirstSteps = false

    static let flags = "--compact, --open, --room, --batteries-at, --batteries-hidden, --broken-setup and --first-steps"

    /// The screen that the picture shows from its top to its end. Without one the picture ends a little below the slab.
    @MainActor var screen: ScreenWithADock? {
        guard room != nil || batteriesAt != nil || batteriesAreHidden else { return nil }
        return ScreenWithADock(room: room ?? ScreenWithADock.usualRoom, batteries: batteriesAreHidden ? nil : batteriesAt ?? ScreenWithADock.usualBatteries)
    }

    /// What the picture is called. The panel as it opens on a new Mac is `panel`, which README.md shows.
    var name: String {
        "panel" + (density == .compact ? "-compact" : "") + (batteriesAreHidden ? "-batteries-hidden" : "") + (setupIsBroken ? "-broken-setup" : "")
            + (showsFirstSteps ? "-first-steps" : "")
            + (opened.map { "-open-\($0)" } ?? "") + (room.map { "-room-\(Int($0))" } ?? "") + (batteriesAt.map { "-batteries-at-\(Int($0))" } ?? "")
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
        batteriesAt = try number("--batteries-at", "how far the batteries' middle is from the screen's left, in points").map(Double.init)
        batteriesAreHidden = has("--batteries-hidden")
        setupIsBroken = has("--broken-setup")
        showsFirstSteps = has("--first-steps")
        if let unknown = arguments.first(where: { $0.hasPrefix("--") }) { throw Usage(says: "there is no flag \(unknown)") }
        if name != PanelForm().name, arguments.first != PictureSet.panel.rawValue { throw Usage(says: "\(Self.flags) are for the set panel") }
        if let batteriesAt, batteriesAreHidden || batteriesAt > Desktop.size.width {
            throw Usage(says: batteriesAreHidden ? "batteries that are hidden are nowhere" : "the screen is \(Int(Desktop.size.width)) points wide")
        }
    }
}

/// A screen with a Dock, on which the panel's slab has this much room: from 6 points under the menu bar to 8 above the Dock,
/// as the app works it out. The picture is the screen's whole height, and as much of its width as the other pictures have.
@MainActor struct ScreenWithADock {
    let room: Double
    /// Where the middle of the batteries is, from the screen's left, or nil where macOS shows none.
    let batteries: Double?
    static let dock = 70.0
    /// The room on the desktop of the other pictures, 900 points high, and where their batteries are.
    static let usualRoom = Desktop.size.height - Desktop.menuBar - PanelLayout.anchorGap - 8 - dock
    static let usualBatteries = Desktop.left + pictureWidth / 2
    static let side = 40.0
    static let pictureWidth = PanelLayout.width + 2 * side

    /// What macOS leaves the apps, between the menu bar and the Dock.
    private var visible: NSRect { NSRect(x: 0, y: 0, width: Desktop.size.width, height: PanelLayout.anchorGap + room + 8) }
    var height: Double { Desktop.menuBar + visible.height + Self.dock }

    /// Where on the screen the picture begins: with the batteries in its middle, or the menu bar's middle where there are none, but
    /// for the screen's ends, past which it does not go. The wallpaper behind it is the same part in every picture.
    var left: Double {
        min(max((batteries ?? Desktop.size.width / 2) - Self.pictureWidth / 2, 0), Desktop.size.width - Self.pictureWidth)
    }

    /// Puts the window where the app puts the panel, by the app's own function, under the batteries or, where macOS shows
    /// none, under the middle of the menu bar. The same function tells the content, through `ceiling`, how high the slab may be.
    ///
    /// Then the window says that it is on screen, though it is not. SwiftUI makes a window as high as its content at the least.
    /// The content asks for no more than it was told, so nothing grows. Were it to ask for more again, the picture would show
    /// a longer slab: AppKit keeps the top of a window that says it is on screen, and lets it grow downward.
    func show(_ window: UnseenPanel, under ceiling: SlabCeiling) {
        let asked = class_getInstanceMethod(NSScreen.self, #selector(getter: NSScreen.visibleFrame))!
        let answer: @convention(block) (AnyObject) -> NSRect = { [visible] _ in visible }
        let macs = method_setImplementation(asked, imp_implementationWithBlock(answer))
        defer { method_setImplementation(asked, macs) }
        let button = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 130, height: Desktop.menuBar))
        let bar = NSWindow(contentRect: NSRect(x: (batteries ?? 0) - 65, y: visible.maxY, width: 130, height: Desktop.menuBar), styleMask: .borderless,
                           backing: .buffered, defer: false)
        bar.isReleasedWhenClosed = false
        bar.contentView = button
        let panel = MenuBarPanel()
        PanelMac.live.place(panel, batteries == nil ? nil : button, ceiling, batteries == nil)
        window.setFrame(panel.frame, display: true)
        window.isSaidToBeVisible = true
    }

    /// The window's bottom left corner in the picture, from the window's own frame.
    func corner(of window: NSWindow) -> CGPoint { CGPoint(x: window.frame.minX - left, y: window.frame.minY + Self.dock) }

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

/// How the batteries are drawn alone: to the week or the session, and with Increase Contrast or Differentiate Without Colour.
/// In the app the menu bar's item reads these two settings from macOS and passes them to the renderer. The tool passes them
/// itself.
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
@MainActor func paintPanel(_ launched: Launched, _ content: some View, form: PanelForm = PanelForm(), ceiling: SlabCeiling? = nil,
                           typed: String? = nil, dark: Bool, to file: URL) async throws -> Bool {
    let hosting = NSHostingController(rootView: content)
    let panel = UnseenPanel(content: hosting)
    panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let shadow = PanelLayout.shadowRoom, host = hosting.view, screen = form.screen
    if let screen {
        guard let ceiling else { throw Usage(says: "a panel on a screen needs the ceiling that its content was given") }
        screen.show(panel, under: ceiling)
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

    let strip = launched.strip(dark: dark), side = ScreenWithADock.side, below = 49.0
    let barMargin = (Desktop.menuBar - strip.size.height) / 2
    let slabTop = barMargin + strip.size.height + PanelLayout.anchorGap
    let slab = host.fittingSize.height - shadow.top
    let size = CGSize(width: ScreenWithADock.pictureWidth, height: screen?.height ?? (slabTop + slab + below).rounded(.up))
    let batteries = CALayer(), window = host.layer!
    batteries.contents = strip.cgImage(forProposedRect: nil, context: nil, hints: nil)
    let middle = screen.flatMap { screen in screen.batteries.map { $0 - screen.left } } ?? size.width / 2
    batteries.frame = CGRect(x: middle - strip.size.width / 2, y: size.height - barMargin - strip.size.height,
                             width: strip.size.width, height: strip.size.height)
    window.removeFromSuperlayer()
    window.anchorPoint = .zero
    window.position = screen?.corner(of: panel) ?? CGPoint(x: side - shadow.side, y: size.height - slabTop + shadow.top - window.bounds.height)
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
