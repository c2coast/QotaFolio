import Foundation

/// The steps of Uninstall that a person reads, so a step that did not go is named with what it left and how he removes
/// that by hand. Deleting the sign-ins is the one that matters and the one that cannot be undone. The others leave a
/// file, a registration, a link, an entry or the app itself, each said by name, because "something went wrong" tells
/// a person nothing he can act on. `UninstallPlaces` says which place each step covers.
public nonisolated enum UninstallStep: Hashable, Sendable, CaseIterable {
    case pollingStopped
    case credentialsDeleted
    case localFilesRemoved
    case openAtLoginUnregistered
    /// `~/.claude/skills/qotafolio`, when it is QotaFolio's, and Claude Code's empty data folder for the plugin.
    case claudeCodeDisconnected
    /// The app's entry under Privacy & Security, Accessibility.
    case accessibilityEntryRemoved
    /// The app's bundle, moved to the Trash.
    case appMovedToTrash

    /// The button beside a step's words, which does the first move of what the person does by hand.
    public enum Help: Sendable {
        case showInFinder, openAccessSettings, openLoginItems
    }

    /// What a step that did not go left on the Mac, as one sentence, and how the person removes it himself.
    public struct Left: Equatable, Sendable {
        public let what: String
        public let byHand: String
        public let help: Help?
    }

    /// The words for this step when it did not go. `identifier` is the app's bundle identifier, which names its files,
    /// and `paneNames` the pane of System Settings, for this macOS, that lists the app under Privacy & Security.
    public func left(identifier: String, paneNames: [String]) -> Left {
        switch self {
        case .pollingStopped:
            Left(what: "The usage checks did not stop in time.", byHand: "Quitting QotaFolio stops them.", help: nil)
        case .credentialsDeleted:
            Left(what: "Your sign-ins may still be in your login keychain.",
                 byHand: "Open Keychain Access, search for \(identifier), and delete what it finds.", help: nil)
        case .localFilesRemoved:
            Left(what: "Some of QotaFolio's files or settings are still in your Library folder.",
                 byHand: "In Finder, delete the files and folders whose names begin with \(identifier).", help: nil)
        case .openAtLoginUnregistered:
            Left(what: "QotaFolio is still in Login Items.",
                 byHand: "Open System Settings, go to General, then Login Items, and remove QotaFolio.", help: .openLoginItems)
        case .claudeCodeDisconnected:
            Left(what: "Claude Code still has QotaFolio's link.",
                 byHand: "Delete ~/.claude/skills/qotafolio in Finder. Claude Code then no longer loads QotaFolio's tools.", help: nil)
        case .accessibilityEntryRemoved:
            Left(what: "QotaFolio is still listed under Privacy & Security, \(paneNames.joined(separator: " or ")).",
                 byHand: "Open System Settings, select QotaFolio in that list, and remove it with the minus button.",
                 help: .openAccessSettings)
        case .appMovedToTrash:
            Left(what: "QotaFolio could not move itself to the Trash.",
                 byHand: "Quit QotaFolio, then drag it from its folder to the Trash.", help: .showInFinder)
        }
    }
}

/// The words of Uninstall's confirmation and of its end, written once. A person reads what goes and what stays before
/// he confirms, and at the end what it could not remove and how he removes that himself.
public nonisolated enum UninstallWords {
    public static let title = "Uninstall QotaFolio?"

    /// What goes, a line for each, in the order a person cares about.
    public static let removes = [
        "The sign-ins it holds, your account list with its usage history, and your settings.",
        "Its link in Claude Code, so new sessions no longer have its tools, and the qota command.",
        "Its permission to read iTerm2's panes.",
        "QotaFolio itself, which goes to the Trash.",
    ]

    public static let removesIntro = "QotaFolio removes everything it put on this Mac, then quits:"

    /// What stays, and what the removal ends on a provider's side.
    public static let stays = "Your Anthropic and ChatGPT accounts stay as they are. QotaFolio ends the permission it holds on your Anthropic account. ChatGPT offers no way to do that, so its permission stays until you remove it yourself."

    /// What it costs to come back.
    public static let noWayBack = "There is no way to get the sign-ins back. To use QotaFolio again, download it and sign in to each account once more."

    public static let confirm = "Uninstall"
    public static let removing = "Uninstalling QotaFolio…"

    /// The end, when every step went.
    public static let done = "QotaFolio is uninstalled."
    public static let doneDetail = "It is in the Trash. Quit it to finish."

    /// The end, when a step did not go.
    public static func notDone(_ count: Int) -> String {
        count == 1 ? "QotaFolio is uninstalled, except for one thing." : "QotaFolio is uninstalled, except for \(count) things."
    }

    public static let leftIntro = "Still on this Mac:"

    /// What Uninstall never removes, said at its end, because macOS or other programs keep it.
    public static let kept = "macOS keeps the empty folders that version 1.0.0 and its widget had, if you used them, and the folder ~/.local/bin stays for the other programs that use it."
}
