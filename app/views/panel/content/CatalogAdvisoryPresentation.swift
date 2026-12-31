import Foundation

/// The grey note about sign-ins that are in the Keychain while the account list is missing or cannot be read.
/// `CatalogRecoveryAdvisoryRow` draws it. Beside a list that is read there is none, also when the Keychain did not answer.
public nonisolated struct CatalogAdvisoryPresentation: Equatable, Sendable {
    public let message: String
    public let accessibilityValue: String

    public init(message: String, accessibilityValue: String) {
        self.message = message
        self.accessibilityValue = accessibilityValue
    }

    /// The advisory, in the words a user reads.
    ///
    /// Two facts are told apart here, and the instruction each carries is the reason they are
    /// told apart at all:
    ///
    /// - **Sign-ins survive.** The Keychain answered, and holds sign-ins that no account of a
    ///   missing or unreadable list names. Nothing has been deleted, so the copy says not to sign
    ///   in again yet.
    /// - **Credential store unreachable.** A separate fact about the Keychain, whose re-check needs
    ///   a relaunch, because the enumeration runs at startup. Its copy says so.
    public static func make(
        advisory: CatalogRecoveryAdvisory,
        loadState: CatalogLoadState
    ) -> CatalogAdvisoryPresentation? {
        switch advisory {
        case .credentialsWithoutCatalog(let count):
            switch loadState {
            case .missing:
                let message = count == 1
                    ? "QotaFolio's account list is missing, but 1 saved sign-in is still in your Mac's Keychain. Nothing has been deleted. Add your account again to continue."
                    : "QotaFolio's account list is missing, but \(count.formatted()) saved sign-ins are still in your Mac's Keychain. Nothing has been deleted. Add your accounts again to continue."
                return CatalogAdvisoryPresentation(message: message, accessibilityValue: message)
            case .unreadable:
                let message = count == 1
                    ? "1 saved sign-in is still in your Mac's Keychain, so do not sign in again yet. Adding and changing accounts stays unavailable until the list can be read."
                    : "\(count.formatted()) saved sign-ins are still in your Mac's Keychain, so do not sign in again yet. Adding and changing accounts stays unavailable until the list can be read."
                return CatalogAdvisoryPresentation(message: message, accessibilityValue: message)
            case .loading, .loaded:
                return nil
            }

        case .credentialStoreUnreachable:
            switch loadState {
            case .missing:
                let message = "QotaFolio couldn't check your saved sign-ins, so it doesn't know which of them are still there. Nothing has been deleted or changed. Quit and reopen QotaFolio to let it check again, or add an account now."
                return CatalogAdvisoryPresentation(message: message, accessibilityValue: message)
            case .unreadable:
                let message = "QotaFolio also couldn't check your saved sign-ins, so it doesn't know which of them remain. Nothing has been deleted or changed, so do not sign in again yet. Adding and changing accounts stays unavailable until the list can be read."
                return CatalogAdvisoryPresentation(message: message, accessibilityValue: message)
            case .loading, .loaded:
                return nil
            }
        }
    }
}
