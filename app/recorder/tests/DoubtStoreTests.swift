import Foundation
import Kit
@testable import Store
import Testing

/// The store's third migration: an account's identity in doubt goes in and comes back. Each expected
/// value is worked by hand.
@Suite("The store and an identity in doubt")
struct DoubtStoreTests {
    let work = AccountID("00000000-0000-4000-8000-00000000000A")
    let home = AccountID("00000000-0000-4000-8000-00000000000B")
    let identity = Account.ProviderIdentity(accountKey: "acct-1", organizationKey: "org-1")

    func account(_ id: AccountID, _ name: String, order: Int, inDoubt: Bool) -> Account {
        Account(id: id, provider: .anthropic, name: name, order: order, status: .connected, identity: identity, identityInDoubt: inDoubt)
    }

    @Test("An identity in doubt is kept with its account, and a later list without the doubt clears it")
    func roundTrip() async throws {
        let recorder = try Recorder(file: try Stores.new())
        let doubted = [account(work, "Work", order: 0, inDoubt: true), account(home, "Home", order: 1, inDoubt: false)]
        try await recorder.setAccounts(doubted)
        #expect(try await recorder.accounts() == .held(doubted))
        let settled = [account(work, "Work", order: 0, inDoubt: false), account(home, "Home", order: 1, inDoubt: false)]
        try await recorder.setAccounts(settled)
        #expect(try await recorder.accounts() == .held(settled))
    }

    @Test("A doubt with no identity is not kept: there is nothing to ask again about")
    func noIdentityNoDoubt() async throws {
        let recorder = try Recorder(file: try Stores.new())
        let bare = Account(id: work, provider: .openai, name: "Work", order: 0, status: .connected, identity: nil, identityInDoubt: true)
        try await recorder.setAccounts([bare])
        #expect(try await recorder.accounts() == .held([
            Account(id: work, provider: .openai, name: "Work", order: 0, status: .connected, identity: nil),
        ]))
    }
}
