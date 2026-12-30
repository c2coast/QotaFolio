import Foundation
import Kit

/// Reads `GET /api/oauth/profile`, which is the only way to learn whose account a grant is.
///
/// ```
/// { "account": { "uuid": "…" }, "organization": { "uuid": "…" } }
/// ```
///
/// The account UUID is the identity, and a response without one tells the app nothing it can
/// use. The answer also carries the person's email address, which is not read: nothing in the
/// app shows it, so nothing keeps it.
public nonisolated enum AnthropicProfileParser {
  public static func parse(_ body: Data) throws -> Account.ProviderIdentity {
    guard body.count <= AnthropicWire.profileMaxResponseBytes else {
      throw UsageProviderError.invalidPayload
    }

    let dto: AnthropicProfileDTO
    do {
      dto = try JSONDecoder().decode(AnthropicProfileDTO.self, from: body)
    } catch {
      throw UsageProviderError.invalidPayload
    }

    guard let accountKey = nonEmpty(dto.accountUUID) else {
      throw UsageProviderError.invalidPayload
    }

    return Account.ProviderIdentity(
      accountKey: accountKey,
      organizationKey: nonEmpty(dto.organizationUUID)
    )
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
      return nil
    }
    return trimmed
  }
}

nonisolated struct AnthropicProfileDTO: Decodable, Sendable {
  let accountUUID: String?
  let organizationUUID: String?

  private enum CodingKeys: String, CodingKey {
    case account
    case organization
  }

  private enum NestedKeys: String, CodingKey {
    case uuid
    case id
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let account = try? container.nestedContainer(keyedBy: NestedKeys.self, forKey: .account)
    let organization = try? container.nestedContainer(keyedBy: NestedKeys.self, forKey: .organization)

    accountUUID = Self.first(of: [.uuid, .id], in: account)
    organizationUUID = Self.first(of: [.uuid, .id], in: organization)
  }

  private static func first(
    of keys: [NestedKeys],
    in container: KeyedDecodingContainer<NestedKeys>?
  ) -> String? {
    guard let container else { return nil }
    for key in keys {
      if let value = WireValue.string(key, from: container) { return value }
    }
    return nil
  }
}
