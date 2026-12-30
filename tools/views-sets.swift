import AppKit
import Kit
import QotaFolioKit
import SwiftUI

// The sets of pictures on a recording, each picture light and dark: the open panel and the two questions it asks about an
// account, every tab of Settings, and each step of adding an account, on the panel and on Settings' sheet. See tools/views
// for the command and the files.

enum PictureSet: String, CaseIterable {
    case panel, settings, addAccount = "add-account"
}

/// How the panel is drawn: its cards regular or compact, and one of them open, counted from one, or none.
struct PanelForm {
    var density = CardDensity.regular
    var opened: Int?

    /// What the picture is called. The panel as it opens on a new Mac is `panel`, which README.md shows.
    var name: String {
        "panel" + (density == .compact ? "-compact" : "") + (opened.map { "-open-\($0)" } ?? "")
    }
}

/// Draws the sets on the recording into the folder, and prints each file's path. A picture that never came to rest is
/// named, because two runs of it may differ.
@MainActor func draw(_ sets: [PictureSet], recording: URL, form: PanelForm, into folder: URL) async throws {
    let launched = try await Launched(recording: recording, scratch: Scratch.folder)
    launched.cardDensity.density = form.density
    let opened = form.opened.flatMap(launched.card)
    if let n = form.opened, opened == nil { throw Usage(says: "the recording has no card \(n)") }
    for set in sets {
        for dark in [false, true] {
            func picture(_ name: String, _ paint: (URL) async throws -> Bool) async throws {
                let file = folder.appending(path: "\(name)-\(dark ? "dark" : "light").png")
                let rested = try await paint(file)
                print(file.path + (rested ? "" : "  never came to rest: two runs may differ"))
            }
            switch set {
            case .panel:
                try await picture(form.name) { try await paintPanel(launched, launched.panel(NoAccounts(), opened: opened), dark: dark, to: $0) }
                // A question takes the cards' place, so it looks the same whatever form they have, and is drawn once.
                guard form.name == PanelForm().name, let first = launched.card(1) else { continue }
                for (name, question) in [("rename", AccountPrompt.rename(first)), ("remove", .remove(first))] {
                    try await picture("panel-\(name)") { try await paintPanel(launched, launched.panel(NoAccounts(), asking: question), dark: dark, to: $0) }
                }
            case .settings:
                for tab in SettingsTab.allCases {
                    // A tab that scrolls is drawn a screenful at a time.
                    var screens = 1, screen = 0
                    while screen < screens {
                        try await picture("settings-\(tab.rawValue)" + (screen == 0 ? "" : "-\(screen + 1)")) {
                            let window = unseenWindow(launched.settings(tab), dark: dark)
                            screens = try await scroll(window, toScreen: screen)
                            return try await paintWindow(window, to: $0)
                        }
                        screen += 1
                    }
                }
            case .addAccount:
                for step in Step.all {
                    try await picture("add-\(step.name)-panel") {
                        try await paintPanel(launched, launched.panel(step.flow(clock: launched.freshClock())), dark: dark, to: $0)
                    }
                    try await picture("add-\(step.name)-sheet") {
                        // The sheet always counts a device code's seconds down, so that picture is drawn again until one is
                        // done within the first second. It has neither glass nor a caret to wait for.
                        for _ in 0..<(step.countsDown ? 10 : 1) {
                            let start = ContinuousClock.now, clock = launched.freshClock()
                            let sheet = SettingsAddFlowSheet(addFlow: step.flow(clock: clock)).environment(\.appClock, clock)
                            let rested = try await paintWindow(unseenWindow(sheet, dark: dark, titled: false), to: $0,
                                                               rest: step.countsDown ? 3 : Paint.rest)
                            if !step.countsDown || (rested && .now - start < .seconds(1)) { return rested }
                        }
                        return false
                    }
                }
            }
        }
    }
    await launched.close()
}

/// The panel over the wallpaper, under the menu bar's batteries.
@MainActor func paintPanel(_ launched: Launched, _ content: some View, dark: Bool, to file: URL) async throws -> Bool {
    let hosting = NSHostingController(rootView: content)
    let panel = UnseenPanel(content: hosting)
    panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let room = PanelLayout.shadowRoom, host = hosting.view
    panel.setContentSize(NSSize(width: PanelLayout.windowWidth, height: PanelLayout.preferredMaxHeight + room.top + room.bottom))
    host.layoutSubtreeIfNeeded()
    // A card measures itself after its first layout, and the slab's height follows.
    try await Task.sleep(for: .milliseconds(300))
    host.layoutSubtreeIfNeeded()
    removeScrollBars(in: host)

    let strip = launched.strip(dark: dark), side = 40.0, below = 49.0
    let barMargin = (Desktop.menuBar - strip.size.height) / 2
    let slabTop = barMargin + strip.size.height + PanelLayout.anchorGap
    let slab = host.fittingSize.height - room.top
    let size = CGSize(width: PanelLayout.width + 2 * side, height: (slabTop + slab + below).rounded(.up))
    let batteries = CALayer(), window = host.layer!
    batteries.contents = strip.cgImage(forProposedRect: nil, context: nil, hints: nil)
    batteries.frame = CGRect(x: (size.width - strip.size.width) / 2, y: size.height - barMargin - strip.size.height,
                             width: strip.size.width, height: strip.size.height)
    window.removeFromSuperlayer()
    window.anchorPoint = .zero
    window.position = CGPoint(x: side - room.side, y: size.height - slabTop + room.top - window.bounds.height)
    return try await Paint.write([Desktop.layer(dark: dark, picture: size), batteries, window], size: size, to: file)
}

/// A window with its title bar, or a sheet, which has none, at its content's size.
@MainActor func unseenWindow(_ content: some View, dark: Bool, titled: Bool = true) -> NSWindow {
    let window = UnseenWindow(contentRect: .zero, styleMask: titled ? [.titled, .closable, .miniaturizable] : [.borderless],
                              backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.depthLimit = .twentyfourBitRGB
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: content)
    window.contentView = host
    window.setContentSize(host.fittingSize)
    host.superview!.wantsLayer = true
    return window
}

/// Scrolls the window's list to one of its screenfuls, and says how many it has: one, for a window that does not scroll.
@MainActor func scroll(_ window: NSWindow, toScreen screen: Int) async throws -> Int {
    window.contentView!.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(300))
    window.contentView!.layoutSubtreeIfNeeded()
    let lists = scrollViews(in: window.contentView!).compactMap { list in list.documentView.map { (list.contentView.bounds.height, $0) } }
    guard let (shown, list) = lists.max(by: { $0.1.frame.height < $1.1.frame.height }), list.frame.height > shown + 1 else { return 1 }
    if screen > 0 { list.scroll(NSPoint(x: 0, y: min(shown * Double(screen), list.frame.height - shown))) }
    return Int((list.frame.height / shown).rounded(.up))
}

/// Takes the scroll bars out of a view that is about to be painted. AppKit shows a list's bar at a scroll and later fades it
/// on the ticks of the Mac's display. With no tick the bar stands still in the picture, as if at rest. That happened in the
/// seconds when one display was changed for another.
@MainActor func removeScrollBars(in view: NSView) {
    for scroll in scrollViews(in: view) { (scroll.hasVerticalScroller, scroll.hasHorizontalScroller) = (false, false) }
}

/// The window's frame and content, on the window's own background.
@MainActor func paintWindow(_ window: NSWindow, to file: URL, rest: Int = Paint.rest) async throws -> Bool {
    let frame = window.contentView!.superview!
    frame.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(300))
    frame.layoutSubtreeIfNeeded()
    removeScrollBars(in: frame)
    frame.displayIfNeeded()
    // Painted whole, the frame's own layer comes out blank, so the layers in it are painted without it: the title bar with
    // the tabs, and the content.
    let back = CALayer()
    window.effectiveAppearance.performAsCurrentDrawingAppearance { back.backgroundColor = NSColor.windowBackgroundColor.cgColor }
    back.frame = CGRect(origin: .zero, size: frame.bounds.size)
    return try await Paint.write([back] + (frame.layer!.sublayers ?? []), size: frame.bounds.size, to: file, rest: rest)
}

/// One step of adding an account, and the provider whose sign-in has it.
struct Step {
    let name: String
    let provider: Provider
    var refusal: AddFlowRefusal?
    var countsDown = false
    let phase: @MainActor (AppClock) -> AccountFlowPhase

    @MainActor func flow(clock: AppClock) -> any AddFlowPresenting {
        let flow = NoAccounts()
        (flow.activeFlow, flow.activeFlowProvider, flow.addFlowRefusal) = (phase(clock), provider, refusal)
        return flow
    }

    static let all: [Step] = [
        Step(name: "naming", provider: .anthropic) { _ in .naming },
        Step(name: "naming-refused", provider: .anthropic, refusal: .accountLimitReached) { _ in .naming },
        Step(name: "starting", provider: .anthropic) { _ in .starting },
        Step(name: "browser", provider: .anthropic) { _ in .waitingInBrowser(authorizationURL: URL(string: "https://claude.ai/oauth/authorize")!) },
        Step(name: "device-code", provider: .openai, countsDown: true) { clock in
            .awaitingDeviceCode(userCode: "ABCD-12345", verificationURL: URL(string: "https://auth.openai.com/codex/device")!,
                                expiresAt: clock.now().addingTimeInterval(900))
        },
        Step(name: "exchanging", provider: .anthropic) { _ in .exchanging },
        Step(name: "storing", provider: .anthropic) { _ in .storing },
    ] + failures.map { name, provider, failure in Step(name: "failed-\(name)", provider: provider) { _ in .failed(failure) } }

    private static let failures: [(String, Provider, AccountFlowFailure)] = [
        ("browser", .anthropic, .signIn(.browserOpenFailed)), ("start-limited", .openai, .signIn(.startFailed(.rateLimited(retryAt: nil)))),
        ("start-unavailable", .openai, .signIn(.startFailed(.unavailable))), ("start-transport", .openai, .signIn(.startFailed(.transport))),
        ("deadline", .anthropic, .signIn(.deadlineExpired)), ("deadline-code", .openai, .signIn(.deadlineExpired)), ("denied", .anthropic, .signIn(.denied)),
        ("listener", .anthropic, .signIn(.listenerUnavailable)), ("exchange", .anthropic, .signIn(.exchangeFailed)), ("scope", .anthropic, .signIn(.scopeNotGranted)),
        ("store", .anthropic, .storeFailed), ("already-connected", .anthropic, .alreadyConnected(accountName: "Work")),
        ("another-account", .anthropic, .anotherAccount(accountName: "Work", other: .new)),
        ("another-account-full", .anthropic, .anotherAccount(accountName: "Work", other: .newInAFullList)),
        ("another-account-listed", .anthropic, .anotherAccount(accountName: "Personal", other: .listed(name: "Work"))), ("keychain", .anthropic, .storageUnavailable),
    ]
}
