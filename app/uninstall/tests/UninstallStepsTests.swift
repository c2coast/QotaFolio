import Foundation
@testable import QotaFolioKit
import Testing

/// What a person reads at Uninstall's end for each thing it could not remove: what is still on the Mac, and how he
/// removes it himself, with the button that takes the first move. The words are written out by hand.
struct UninstallStepsTests {
    let id = "net.c2coast.QotaFolio"

    func said(_ step: UninstallStep, panes: [String] = ["Accessibility"]) -> [String?] {
        let left = step.left(identifier: id, paneNames: panes)
        return [left.what, left.byHand, left.help.map { "\($0)" }]
    }

    @Test func `each thing it could not remove is named, with how to remove it by hand`() {
        #expect(said(.pollingStopped) == ["The usage checks did not stop in time.", "Quitting QotaFolio stops them.", nil])
        #expect(said(.credentialsDeleted) == [
            "Your sign-ins may still be in your login keychain.",
            "Open Keychain Access, search for net.c2coast.QotaFolio, and delete what it finds.", nil,
        ])
        #expect(said(.localFilesRemoved) == [
            "Some of QotaFolio's files or settings are still in your Library folder.",
            "In Finder, delete the files and folders whose names begin with net.c2coast.QotaFolio.", nil,
        ])
        #expect(said(.openAtLoginUnregistered) == [
            "QotaFolio is still in Login Items.",
            "Open System Settings, go to General, then Login Items, and remove QotaFolio.", "openLoginItems",
        ])
        #expect(said(.claudeCodeDisconnected) == [
            "Claude Code still has QotaFolio's link.",
            "Delete ~/.claude/skills/qotafolio in Finder. Claude Code then no longer loads QotaFolio's tools.", nil,
        ])
        #expect(said(.appMovedToTrash) == [
            "QotaFolio could not move itself to the Trash.", "Quit QotaFolio, then drag it from its folder to the Trash.", "showInFinder",
        ])
    }

    @Test func `the Accessibility entry is named by the pane of this macOS, and removed with the minus button`() {
        #expect(said(.accessibilityEntryRemoved) == [
            "QotaFolio is still listed under Privacy & Security, Accessibility.",
            "Open System Settings, select QotaFolio in that list, and remove it with the minus button.", "openAccessSettings",
        ])
        #expect(said(.accessibilityEntryRemoved, panes: ["System & App Protection Override", "Accessibility"])[0]
            == "QotaFolio is still listed under Privacy & Security, System & App Protection Override or Accessibility.")
    }

    @Test func `no two steps say the same thing`() {
        let all = UninstallStep.allCases.map { $0.left(identifier: id, paneNames: ["Accessibility"]).what }
        #expect(Set(all).count == UninstallStep.allCases.count)
    }

    @Test func `the end counts what is left`() {
        #expect(UninstallWords.notDone(1) == "QotaFolio is uninstalled, except for 1 thing.")
        #expect(UninstallWords.notDone(2) == "QotaFolio is uninstalled, except for 2 things.")
    }
}
