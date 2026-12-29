import Foundation
import Kit
import QotaFolioModel

/// One item's sign-in: its revision, when it was received, its provider, its two tokens, when the access token runs
/// out, and the provider's own id for the account where the grant carries one.
///
/// This is the one type in the app that holds both halves of a credential. SecretString keeps the raw String out of
/// the type's storage, so interpolation, String(describing:), String(reflecting:), Mirror and dump() are covered at
/// once. The wire format is untouched by it: SecretString encodes through a single value container, so each token
/// is a bare plist string under its key.
nonisolated struct StoredTokenEnvelope: Codable, Equatable, Sendable {
    static let schemaVersion: UInt16 = 1

    let schemaVersion: UInt16
    let revision: CredentialRevision
    let receivedAt: Date
    let provider: Provider
    let accessToken: SecretString
    let refreshToken: SecretString
    let expiresAt: Date?
    let account: SecretString?

    init(
        revision: CredentialRevision,
        receivedAt: Date,
        provider: Provider,
        accessToken: SecretString,
        refreshToken: SecretString,
        expiresAt: Date?,
        account: SecretString?
    ) {
        schemaVersion = Self.schemaVersion
        (self.revision, self.receivedAt, self.provider) = (revision, receivedAt, provider)
        (self.accessToken, self.refreshToken, self.expiresAt, self.account) = (accessToken, refreshToken, expiresAt, account)
    }

    /// The shape the provider's folder gives its sign-in.
    var shape: TokenShape { ProviderSignIn.of(provider).token }
}

/// The bytes, as version 1.4.0 writes them: a binary property list of one dictionary, its keys in this order.
/// `provider` is the provider's word, and `payloadType` is the same word a second time. The expiry and the account are
/// under the keys the provider's shape names, the account first, and an expiry the grant did not say is left out.
extension StoredTokenEnvelope {
    private struct Key: CodingKey {
        let stringValue: String
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }

        static let schemaVersion = Key("schemaVersion"), revision = Key("revision"), receivedAt = Key("receivedAt")
        static let provider = Key("provider"), payloadType = Key("payloadType")
        static let accessToken = Key("accessToken"), refreshToken = Key("refreshToken")
    }

    nonisolated init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        let decodedSchemaVersion = try values.decode(UInt16.self, forKey: .schemaVersion)
        guard decodedSchemaVersion == Self.schemaVersion else {
            throw EnvelopeError.unknownSchema(decodedSchemaVersion)
        }
        let revision = try values.decode(CredentialRevision.self, forKey: .revision)
        let receivedAt = try values.decode(Date.self, forKey: .receivedAt)
        // A word no folder names refuses the item. Read as another provider's, it would cost its account the sign-in.
        guard let provider = Provider(rawValue: try values.decode(String.self, forKey: .provider)) else {
            throw EnvelopeError.unknownProvider
        }
        guard try values.decode(String.self, forKey: .payloadType) == provider.rawValue else {
            throw EnvelopeError.providerPayloadMismatch
        }
        let shape = ProviderSignIn.of(provider).token
        let accessToken = try values.decode(SecretString.self, forKey: .accessToken)
        let refreshToken = try values.decode(SecretString.self, forKey: .refreshToken)
        let account = try shape.accountKey.map { try values.decode(SecretString.self, forKey: Key($0)) }
        let expiresAt = shape.alwaysExpires
            ? try values.decode(Date.self, forKey: Key(shape.expiryKey))
            : try values.decodeIfPresent(Date.self, forKey: Key(shape.expiryKey))
        guard let whole = Self.whole(
            revision: revision, receivedAt: receivedAt, provider: provider, accessToken: accessToken,
            refreshToken: refreshToken, expiresAt: expiresAt, account: account
        ) else {
            throw EnvelopeError.malformed
        }
        self = whole
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(schemaVersion, forKey: .schemaVersion)
        try values.encode(revision, forKey: .revision)
        try values.encode(receivedAt, forKey: .receivedAt)
        try values.encode(provider.rawValue, forKey: .provider)
        try values.encode(provider.rawValue, forKey: .payloadType)
        try values.encode(accessToken, forKey: .accessToken)
        try values.encode(refreshToken, forKey: .refreshToken)
        // Bytes the provider's shape could not read back are not written.
        let shape = self.shape
        guard expiresAt != nil || !shape.alwaysExpires, account != nil || shape.accountKey == nil else {
            throw EnvelopeError.malformed
        }
        if let accountKey = shape.accountKey, let account {
            try values.encode(account, forKey: Key(accountKey))
        }
        try values.encodeIfPresent(expiresAt, forKey: Key(shape.expiryKey))
    }
}

nonisolated enum StoredTokenCoder {
    static func encode(_ envelope: StoredTokenEnvelope) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(envelope)
    }

    static func decode(_ data: Data) throws -> StoredTokenEnvelope {
        try PropertyListDecoder().decode(StoredTokenEnvelope.self, from: data)
    }
}

nonisolated enum EnvelopeError: Error, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    case unknownSchema(UInt16)
    case malformed
    case unknownProvider
    case providerPayloadMismatch

    var description: String {
        switch self {
        case .unknownSchema:
            "credential envelope schema is unsupported"
        case .malformed:
            "credential envelope is malformed"
        case .unknownProvider:
            "credential envelope provider is unknown"
        case .providerPayloadMismatch:
            "credential envelope provider does not match its payload"
        }
    }

    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: []) }
}
