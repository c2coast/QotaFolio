@testable import QotaFolioKit
import Testing

/// The grey note about sign-ins that are in the Keychain while the account list is not to be had: one sentence for each fact and
/// each state of the list. `recordings/usage/unreadable` and `recordings/usage/recovery` show two of the six.
@Suite("The note about sign-ins in the Keychain")
struct KeychainNoteTests {
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let fact: CatalogRecoveryAdvisory
        let list: CatalogLoadState
        let says: String
    }

    static let cases = [
        Case(testDescription: "one sign-in, and the list is missing", fact: .credentialsWithoutCatalog(count: 1), list: .missing,
             says: "QotaFolio's account list is missing, but 1 saved sign-in is still in your Mac's Keychain. Nothing has been deleted. Add your account again to continue."),
        Case(testDescription: "three sign-ins, and the list is missing", fact: .credentialsWithoutCatalog(count: 3), list: .missing,
             says: "QotaFolio's account list is missing, but 3 saved sign-ins are still in your Mac's Keychain. Nothing has been deleted. Add your accounts again to continue."),
        Case(testDescription: "one sign-in, and the list cannot be read", fact: .credentialsWithoutCatalog(count: 1), list: .unreadable,
             says: "1 saved sign-in is still in your Mac's Keychain, so do not sign in again yet. Adding and changing accounts stays unavailable until the list can be read."),
        Case(testDescription: "three sign-ins, and the list cannot be read", fact: .credentialsWithoutCatalog(count: 3), list: .unreadable,
             says: "3 saved sign-ins are still in your Mac's Keychain, so do not sign in again yet. Adding and changing accounts stays unavailable until the list can be read."),
        Case(testDescription: "the Keychain did not answer, and the list is missing", fact: .credentialStoreUnreachable, list: .missing,
             says: "QotaFolio couldn't check your saved sign-ins, so it doesn't know which of them are still there. Nothing has been deleted or changed. "
                 + "Quit and reopen QotaFolio to let it check again, or add an account now."),
        Case(testDescription: "the Keychain did not answer, and the list cannot be read", fact: .credentialStoreUnreachable, list: .unreadable,
             says: "QotaFolio also couldn't check your saved sign-ins, so it doesn't know which of them remain. Nothing has been deleted or changed, so do not sign in again yet. "
                 + "Adding and changing accounts stays unavailable until the list can be read."),
    ]

    @Test("Each fact has its sentence for a list that is missing and one that cannot be read, drawn and aloud alike", arguments: cases)
    func says(_ expected: Case) {
        let note = CatalogAdvisoryPresentation.make(advisory: expected.fact, loadState: expected.list)
        #expect(note?.message == expected.says)
        #expect(note?.accessibilityValue == expected.says)
    }

    @Test("Sign-ins beside a list that is read, or not read yet, are not spoken of", arguments: [CatalogLoadState.loading, .loaded])
    func nothing(list: CatalogLoadState) {
        #expect(CatalogAdvisoryPresentation.make(advisory: .credentialsWithoutCatalog(count: 1), loadState: list) == nil)
    }

    /// A launch that could not check the Keychain sets the fact on a list that reads too, and `LaunchSweep` says there that silence is
    /// wrong.
    @Test("Odd: a Keychain that did not answer is not spoken of beside a list that is read", arguments: [CatalogLoadState.loading, .loaded])
    func unreachable(list: CatalogLoadState) {
        #expect(CatalogAdvisoryPresentation.make(advisory: .credentialStoreUnreachable, loadState: list) == nil)
    }
}
