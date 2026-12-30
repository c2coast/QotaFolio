import Foundation
import Kit

/// Version 1.0.0's list of accounts, `catalog.json`, read as strictly as 1.0.0 read it. A catalog
/// that breaks one of its rules is not a catalog, and nothing of it is read: no more than five
/// accounts, no id twice, each sign-in named from its own id, a failed revision only on an account
/// that needs a new sign-in, and 128 KiB at most. A provider identity that does not read is left
/// out, as 1.0.0 left it out, and the email address 1.0.0 wrote in it is not read.
///
/// Pure functions of the file's bytes: `accounts`, which the migration reads, and `withoutAddresses`, the
/// bytes `Recorder.forgetAddresses(in:)` puts in their place.
public nonisolated enum LegacyCatalog {
    /// The accounts in the file's order, each with its id, provider, name, place and status as written.
    public static func accounts(_ data: Data) throws -> [Account] {
        guard data.count <= 128 * 1024 else { throw LegacyHistory.Unreadable(description: "a catalog of \(data.count) bytes; 1.0.0 read 128 KiB at most") }
        let catalog: Catalog
        do {
            catalog = try JSONDecoder().decode(Catalog.self, from: data)
        } catch {
            throw LegacyHistory.Unreadable(description: "not a catalog of version 1.0.0: \(error)")
        }
        guard catalog.schemaVersion == 1 else {
            throw LegacyHistory.Unreadable(description: "a catalog of schema version \(catalog.schemaVersion); version 1.0.0 wrote 1")
        }
        guard catalog.accounts.count <= 5 else { throw LegacyHistory.Unreadable(description: "a catalog of \(catalog.accounts.count) accounts; 1.0.0 kept 5 at most") }
        var ids = Set<UUID>(), references = Set<String>()
        return try catalog.accounts.map { row in
            let id = row.id.rawValue
            guard ids.insert(id).inserted, references.insert(row.credentialReference).inserted else {
                throw LegacyHistory.Unreadable(description: "a catalog that holds one account or one sign-in twice")
            }
            guard row.credentialReference == "account/\(id.uuidString)" else {
                throw LegacyHistory.Unreadable(description: "a catalog whose sign-in is not named from its account's id")
            }
            let status: Account.Status
            switch row.status {
            case "connected" where row.failedRevision == nil: status = .connected
            case "needsReauthentication": status = .needsSignIn(failedRevision: row.failedRevision?.rawValue.uuidString)
            default: throw LegacyHistory.Unreadable(description: "a catalog account whose status is \(row.status), with a failed revision: \(row.failedRevision != nil)")
            }
            guard let provider = Provider(rawValue: row.provider) else {
                throw LegacyHistory.Unreadable(description: "a catalog account of the provider \(row.provider)")
            }
            return Account(id: AccountID(id.uuidString), provider: provider, name: row.name, order: row.displayOrder, status: status,
                           identity: row.providerIdentity.map { .init(accountKey: $0.accountKey, organizationKey: $0.organizationKey) })
        }
    }

    /// The same catalog with no email address in it, or nil when there is nothing to take out: it holds none, or
    /// it is not a catalog. It reads to the same accounts.
    ///
    /// The key goes with its value. 1.0.0 wrote no key for an account whose address it did not know, and reads such
    /// an identity whole. The keys stay in the order 1.0.0 wrote them, sorted.
    public static func withoutAddresses(_ data: Data) -> Data? {
        guard let accounts = try? accounts(data),
              var catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var rows = catalog["accounts"] as? [[String: Any]] else { return nil }
        var found = false
        for index in rows.indices {
            guard var identity = rows[index]["providerIdentity"] as? [String: Any],
                  identity.removeValue(forKey: "emailAddress") is String else { continue }
            rows[index]["providerIdentity"] = identity
            found = true
        }
        guard found else { return nil }
        catalog["accounts"] = rows
        guard let changed = try? JSONSerialization.data(withJSONObject: catalog, options: .sortedKeys),
              (try? Self.accounts(changed)) == accounts else { return nil }
        return changed
    }
}

private nonisolated struct Catalog: Decodable {
    let schemaVersion: Int
    let accounts: [Row]

    struct Row: Decodable {
        let id: Wrapped
        let name: String
        let provider: String
        let credentialReference: String
        let displayOrder: Int
        let status: String
        let failedRevision: Wrapped?
        let providerIdentity: Identity?

        enum CodingKeys: String, CodingKey {
            case id, name, provider, credentialReference, displayOrder, status, failedRevision, providerIdentity
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(Wrapped.self, forKey: .id)
            name = try values.decode(String.self, forKey: .name)
            provider = try values.decode(String.self, forKey: .provider)
            credentialReference = try values.decode(String.self, forKey: .credentialReference)
            displayOrder = try values.decode(Int.self, forKey: .displayOrder)
            status = try values.decode(String.self, forKey: .status)
            failedRevision = try values.decodeIfPresent(Wrapped.self, forKey: .failedRevision)
            providerIdentity = try? values.decodeIfPresent(Identity.self, forKey: .providerIdentity)
        }
    }

    /// A UUID as 1.0.0 wrapped it: `{"rawValue": "…"}`.
    struct Wrapped: Decodable { let rawValue: UUID }

    struct Identity: Decodable {
        let accountKey: String
        let organizationKey: String?
    }
}
