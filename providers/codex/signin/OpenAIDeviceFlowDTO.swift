import Foundation
import QotaFolioCore

/// `POST /api/accounts/deviceauth/usercode`, decoded for what the server actually sends.
///
/// Verified against the live endpoint on 2026-08-27, twice. The shape it returned, written the
/// only way a captured wire example may be written here — **field names and types, never
/// values**:
///
/// ```
/// HTTP 200 · {"device_auth_id": string,
///              "user_code":     string,
///              "interval":      string holding a number,
///              "expires_at":    ISO 8601 with six fractional digits and a UTC offset}
/// ```
///
/// The rule is not decoration. Three of the four fields above are credential material or
/// credential-adjacent, a comment survives in git history after any deletion, and sorting live
/// fields into safe and unsafe by hand is exactly the judgement that gets one wrong. A type
/// tells the next reader everything the value would have.
///
/// `interval` is a **string**. A string and a number are both read: this endpoint is undocumented,
/// as the usage endpoint is, and its types are nobody's promise.
nonisolated struct OpenAIDeviceUsercodeDTO: Decodable, Sendable {
    let deviceAuthID: SecretString?
    // `userCode` is the ONE credential-adjacent value the product shows on purpose — see the
    // rendering rule on AccountFlowPhase. It stays a plain String deliberately, so it is not
    // redacted where a SecretString would be.
    let userCode: String?
    let interval: Double?
    /// When the server says this code stops working.
    let expiresAt: Date?

    private enum CodingKeys: String, CodingKey {
        case deviceAuthID = "device_auth_id"
        case userCode = "user_code"
        case interval
        case expiresAt = "expires_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceAuthID = try? container.decode(SecretString.self, forKey: .deviceAuthID)
        userCode = WireValue.string(.userCode, from: container)
        interval = WireValue.double(.interval, from: container)
        expiresAt = WireValue.string(.expiresAt, from: container).flatMap(WireValue.date(fromISO8601:))
    }
}

// A whole OpenAI grant: the authorization code, the PKCE challenge and the PKCE verifier
// together, each a `SecretString`.
//
// No successful poll answer from this endpoint has been recorded, so none of the three types is
// confirmed, and the one field of this flow that has been seen came as a string where a number
// was expected. So each is read as a string or as a whole number. What is confirmed against the
// live server is the unapproved case: HTTP 403 with `error.code = deviceauth_authorization_pending`,
// which the client reads as pending.
//
// A 200 from this endpoint is written here by its shape, never its body. It is the one answer in
// the app that carries a whole grant, `authorization_code`, `code_challenge` and `code_verifier` in
// one object, and a body pasted here is a live grant in git history, where no later deletion
// reaches it. The shape, and all of it, is:
//
//     HTTP 200 · {"authorization_code": string, "code_challenge": string, "code_verifier": string}
//
// A field that comes in another type, or that is not in the shape above, is said in words below
// this line, never by its value.
nonisolated struct OpenAIDevicePollDTO: Decodable, Sendable {
    let authorizationCode: SecretString?
    let codeChallenge: SecretString?
    let codeVerifier: SecretString?

    private enum CodingKeys: String, CodingKey {
        case authorizationCode = "authorization_code"
        case codeChallenge = "code_challenge"
        case codeVerifier = "code_verifier"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        authorizationCode = Self.secret(.authorizationCode, from: container)
        codeChallenge = Self.secret(.codeChallenge, from: container)
        codeVerifier = Self.secret(.codeVerifier, from: container)
    }

    /// A grant value, whether the server quoted it or not. The `SecretString` is built from
    /// the decoded text, so the raw value never lands in a plain `String` on the way through.
    private static func secret(
        _ key: CodingKeys,
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> SecretString? {
        if let value = try? container.decode(SecretString.self, forKey: key) {
            return value
        }
        guard
            container.contains(key),
            (try? container.decodeNil(forKey: key)) != true,
            let number = try? container.decode(Double.self, forKey: key),
            number == number.rounded()
        else {
            return nil
        }
        return SecretString(String(Int64(number)))
    }
}
