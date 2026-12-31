import Kit

/// The accessibility identifiers of the menu bar's item, the panel, a sign-in, Uninstall and an account. The verify skill's
/// recipes and `tools/signin-places` press by them, so the spelling of one does not change. No person reads or hears one.
/// Some of Settings' identifiers are here, some are in `SettingsAXIdentifiers`, and some are written where they are used.
nonisolated enum AXIdentifiers {
    static let statusItem = "qotafolio.statusItem"
    static let panel = "qotafolio.panel"
    static let accountList = "qotafolio.accounts.list"
    static let catalogRecoveryAdvisory = "qotafolio.catalog.recoveryAdvisory"
    static let authHeading = "qotafolio.auth.add.heading"
    static let authError = "qotafolio.auth.error"
    static let authNameField = "qotafolio.auth.nameField"
    static let authProvider = "qotafolio.auth.provider"
    static let authContinue = "qotafolio.auth.continue"
    static let authCancel = "qotafolio.auth.cancel"
    static let authDismissFailure = "qotafolio.auth.dismissFailure"
    static let authAddAnother = "qotafolio.auth.addAnother"
    static let authDisclosure = "qotafolio.auth.disclosure"
    // A sign-in step's identifiers, named by its kind of sign-in. Their values keep 1.4.0's spelling, in which a
    // device-code step's words are "chatgpt" and a browser step's "anthropic", because the verify skill's
    // recipes press them. A provider's kind of sign-in picks them, never its name.
    static let deviceCode = "qotafolio.auth.chatgpt.code"
    static let deviceCodeCopy = "qotafolio.auth.chatgpt.copyCode"
    static let deviceCodeOpenPage = "qotafolio.auth.chatgpt.openVerification"
    static let deviceCodeCopyAddress = "qotafolio.auth.chatgpt.copyVerificationURL"
    static let deviceCodeStatus = "qotafolio.auth.chatgpt.status"
    static let deviceCodeGetNew = "qotafolio.auth.chatgpt.getNewCode"
    static let deviceCodeRetry = "qotafolio.auth.chatgpt.retry"
    static let browserStatus = "qotafolio.auth.anthropic.status"
    static let browserOpenAgain = "qotafolio.auth.anthropic.openBrowser"
    static let browserRetry = "qotafolio.auth.anthropic.retry"
    static let accountPrompt = "qotafolio.account.prompt"
    static let accountPromptCaption = "qotafolio.account.prompt.caption"
    static let renameField = "qotafolio.account.rename.field"
    static let renameSave = "qotafolio.account.rename.save"
    static let renameCancel = "qotafolio.account.rename.cancel"
    static let removeConfirm = "qotafolio.account.remove.confirm"
    static let removeCancel = "qotafolio.account.remove.cancel"
    static let footerAddAccount = "qotafolio.footer.addAccount"
    static let footerRefresh = "qotafolio.footer.refresh"
    static let footerCompactCards = "qotafolio.footer.compactCards"
    static let footerCompactCardsButton = "qotafolio.footer.compactCardsButton"
    static let footerSettings = "qotafolio.footer.settings"
    static let footerQuit = "qotafolio.footer.quit"
    static let footerMore = "qotafolio.footer.more"
    static let menuBarPlacementAdvisory = "qotafolio.panel.placementAdvisory"
    static let settingsAccountsAdd = "qotafolio.settings.accounts.addAccount"
    static let settingsUninstall = "qotafolio.settings.uninstall"
    static let uninstallConfirmation = "qotafolio.uninstall.confirmation"
    static let uninstallConfirm = "qotafolio.uninstall.confirm"
    static let uninstallCancel = "qotafolio.uninstall.cancel"
    static let uninstallProgress = "qotafolio.uninstall.progress"
    static let uninstallFailure = "qotafolio.uninstall.failure"
    static let uninstallSuccess = "qotafolio.uninstall.success"
    static let uninstallShowInFinder = "qotafolio.uninstall.showInFinder"

    /// An account's id as every identifier spells it: in lower case, as `qfv id` prints it and the verify skill's recipes
    /// press by it. The store holds the id in upper case.
    static func name(of id: AccountID) -> String {
        id.rawValue.lowercased()
    }

    static func accountSummary(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).summary"
    }

    static func accountMoreActions(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moreActions"
    }

    static func accountReauthenticate(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).reauthenticate"
    }

    /// The caption an account card prints because a Reconnect press did nothing. Same shape as
    /// every account-scoped identifier beside it.
    static func accountReconnectRefusal(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).reconnectRefusal"
    }

    static func accountRetry(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).retry"
    }

    static func accountOpenSettings(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).openSettings"
    }

    static func accountMoveToTop(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveToTop"
    }

    static func accountMoveUp(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveUp"
    }

    static func accountMoveDown(_ id: AccountID) -> String {
        "qotafolio.account.\(name(of: id)).moveDown"
    }
}
