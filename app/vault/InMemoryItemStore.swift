#if DEBUG
import Foundation
import QotaFolioModel
import Synchronization

/// Sign-ins kept in memory. The vault's tests run on it, and a Debug build can run the real wiring
/// on it with no real sign-in. A Release build does not hold it.
///
/// It answers as `KeychainTokenStore` does wherever the vault can tell the difference. An item
/// that is not there reads as nil, and deleting it is a success. A whole-service delete takes
/// every item. A listing gives the items' names and never their data. A refusal throws
/// `KeychainError.unavailable`, which is what the locked Keychain throws. Refusing the reads while
/// the listing still answers is the partial read, the locked Keychain's own shape: the names
/// answer, and the items do not.
public nonisolated final class InMemoryItemStore: CredentialItemStore {
    /// A kind of call the store can be told to refuse.
    public nonisolated enum Call: Hashable, Sendable {
        case list, read, write, delete
    }

    private struct State: Sendable {
        var items: [CredentialReference: Data]
        var refused: Set<Call> = []
    }

    private let state: Mutex<State>

    public init(items: [CredentialReference: Data] = [:]) {
        state = Mutex(State(items: items))
    }

    /// From now on the store refuses exactly these calls. An empty set has it answer every call again.
    public func refuse(_ calls: Set<Call>) {
        state.withLock { $0.refused = calls }
    }

    /// The items as they stand, read without asking the store, so a refusal does not hide them.
    var items: [CredentialReference: Data] {
        state.withLock { $0.items }
    }

    public func read(_ reference: CredentialReference) throws -> Data? {
        try answer(.read) { $0.items[reference] }
    }

    public func upsert(_ data: Data, for reference: CredentialReference) throws {
        try answer(.write) { $0.items[reference] = data }
    }

    public func delete(_ reference: CredentialReference) throws {
        try answer(.delete) { $0.items[reference] = nil }
    }

    public func deleteAllOwnedItems() throws {
        try answer(.delete) { $0.items.removeAll() }
    }

    public func enumerateReferences() throws -> Set<CredentialReference> {
        try answer(.list) { Set($0.items.keys) }
    }

    private func answer<Answer: Sendable>(_ call: Call, _ body: (inout State) -> Answer) throws -> Answer {
        try state.withLock { state in
            guard !state.refused.contains(call) else { throw KeychainError.unavailable }
            return body(&state)
        }
    }
}
#endif
