import Foundation
import Kit

public nonisolated enum AXIdentifiers {
    public static let statusItem = "qotafolio.statusItem"
    public static let panel = "qotafolio.panel"
    public static let accountList = "qotafolio.accounts.list"
    public static let catalogRecoveryAdvisory = "qotafolio.catalog.recoveryAdvisory"
    public static let authHeading = "qotafolio.auth.add.heading"
    public static let authError = "qotafolio.auth.error"
    public static let authNameField = "qotafolio.auth.nameField"
    public static let authProvider = "qotafolio.auth.provider"
    public static let authContinue = "qotafolio.auth.continue"
    public static let authCancel = "qotafolio.auth.cancel"
    public static let authDismissFailure = "qotafolio.auth.dismissFailure"
    public static let authAddAnother = "qotafolio.auth.addAnother"
    public static let authDisclosure = "qotafolio.auth.disclosure"
    // A sign-in step's identifiers, named by its kind of sign-in. Their values keep 1.4.0's spelling, in which a
    // device-code step's words are "chatgpt" and a browser step's "anthropic", because the verify skill's
    // recipes press them. A provider's kind of sign-in picks them, never its name.
    public static let deviceCode = "qotafolio.auth.chatgpt.code"
    public static let deviceCodeCopy = "qotafolio.auth.chatgpt.copyCode"
    public static let deviceCodeOpenPage = "qotafolio.auth.chatgpt.openVerification"
    public static let deviceCodeCopyAddress = "qotafolio.auth.chatgpt.copyVerificationURL"
    public static let deviceCodeStatus = "qotafolio.auth.chatgpt.status"
    public static let deviceCodeGetNew = "qotafolio.auth.chatgpt.getNewCode"
    public static let deviceCodeRetry = "qotafolio.auth.chatgpt.retry"
    public static let browserStatus = "qotafolio.auth.anthropic.status"
    public static let browserOpenAgain = "qotafolio.auth.anthropic.openBrowser"
    public static let browserRetry = "qotafolio.auth.anthropic.retry"
    public static let accountPrompt = "qotafolio.account.prompt"
    public static let accountPromptCaption = "qotafolio.account.prompt.caption"
    public static let renameField = "qotafolio.account.rename.field"
    public static let renameSave = "qotafolio.account.rename.save"
    public static let renameCancel = "qotafolio.account.rename.cancel"
    public static let removeConfirm = "qotafolio.account.remove.confirm"
    public static let removeCancel = "qotafolio.account.remove.cancel"
    public static let footerAddAccount = "qotafolio.footer.addAccount"
    public static let footerRefresh = "qotafolio.footer.refresh"
    public static let footerCompactCards = "qotafolio.footer.compactCards"
    public static let footerCompactCardsButton = "qotafolio.footer.compactCardsButton"
    public static let footerSettings = "qotafolio.footer.settings"
    public static let footerQuit = "qotafolio.footer.quit"
    public static let footerMore = "qotafolio.footer.more"
    public static let menuBarPlacementAdvisory = "qotafolio.panel.placementAdvisory"
    public static let settingsAccountsAdd = "qotafolio.settings.accounts.addAccount"
    public static let settingsUninstall = "qotafolio.settings.uninstall"
    public static let uninstallConfirmation = "qotafolio.uninstall.confirmation"
    public static let uninstallConfirm = "qotafolio.uninstall.confirm"
    public static let uninstallCancel = "qotafolio.uninstall.cancel"
    public static let uninstallProgress = "qotafolio.uninstall.progress"
    public static let uninstallFailure = "qotafolio.uninstall.failure"
    public static let uninstallSuccess = "qotafolio.uninstall.success"
    public static let uninstallShowInFinder = "qotafolio.uninstall.showInFinder"

    /// An account's id as every identifier spells it: in lower case, as `qfv id` prints it and the verify skill's recipes
    /// press by it. The store holds the id in upper case.
    static func name(of id: AccountID) -> String {
        id.rawValue.lowercased()
    }

    public static func accountSummary(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).summary"
    }

    public static func accountMoreActions(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moreActions"
    }

    public static func accountReauthenticate(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).reauthenticate"
    }

    /// The caption an account card prints because a Reconnect press did nothing. Same shape as
    /// every account-scoped identifier beside it.
    public static func accountReconnectRefusal(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).reconnectRefusal"
    }

    public static func accountRetry(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).retry"
    }

    public static func accountOpenSettings(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).openSettings"
    }

    public static func accountMoveToTop(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveToTop"
    }

    public static func accountMoveUp(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveUp"
    }

    public static func accountMoveDown(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveDown"
    }
}
