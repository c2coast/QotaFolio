import Foundation

/// What a token endpoint said when it refused, in the shape of RFC 6749, section 5.2. Anthropic's refusal of a refresh
/// token it does not honour is 85 bytes with status 400:
/// `{"error": "invalid_grant", "error_description": "Refresh token not found or invalid"}`.
///
/// Neither field is secret, and the log prints both. Both are the provider's text, so each is kept as the RFC lets a
/// provider write it: printable ASCII without the quote and the backslash. Any other character becomes `?`, and a field
/// longer than its bound is cut to the bound, its last three characters `...`. So a hostile answer can neither flood
/// the log nor close the quotes the log puts the field in.
public nonisolated struct OAuthRefusal: Sendable, Equatable {
    /// One field as the log may print it: the provider's words, kept as above, or withheld because they held part of
    /// the token the request carried.
    public enum Words: Sendable, Equatable {
        case said(String)
        case withheld
    }

    /// The `error` code, such as `invalid_grant`.
    public let error: Words
    /// The `error_description`, when the answer carried one.
    public let description: Words?

    public static let errorBound = 64
    public static let descriptionBound = 200
    /// The shortest run of a token's characters that is withheld.
    public static let tokenSlice = 8

    /// The refusal `body` holds, or none when the body is not a JSON object whose `error` is a string with text.
    public init?(body: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let error = object["error"] as? String, !error.isEmpty else {
            return nil
        }
        let description = object["error_description"] as? String
        self.init(error: error, description: description?.isEmpty == false ? description : nil)
    }

    public init(error: String, description: String?) {
        self.error = .said(Self.kept(error, bound: Self.errorBound))
        self.description = description.map { .said(Self.kept($0, bound: Self.descriptionBound)) }
    }

    private init(error: Words, description: Words?) {
        self.error = error
        self.description = description
    }

    /// The provider's words on why it refused, as a person may read them: the description, when the answer carried
    /// one and it holds no part of the token. Nil when it was withheld or never said.
    public var reason: String? {
        guard case .said(let text)? = description else { return nil }
        return text
    }

    /// Whether the provider refused with this `error` code.
    public func isError(_ code: String) -> Bool {
        error == .said(code)
    }

    /// This refusal, with each field withheld that holds `secret` whole or `tokenSlice` of its characters in a row.
    /// A provider that echoes the refresh token it refused would otherwise write it into the log.
    public func withholding(_ secret: SecretString) -> OAuthRefusal {
        var slices: Set<[UInt8]> = []
        secret.withUnsafeRawValue { raw in
            let bytes = Array(raw.utf8)
            let width = min(Self.tokenSlice, bytes.count)
            guard width > 0 else { return }
            slices = Set((0...(bytes.count - width)).map { Array(bytes[$0..<($0 + width)]) })
        }
        guard let width = slices.first?.count else { return self }
        func hidden(_ words: Words) -> Words {
            guard case .said(let text) = words else { return words }
            let bytes = Array(text.utf8)
            guard bytes.count >= width else { return words }
            let holds = (0...(bytes.count - width)).contains { slices.contains(Array(bytes[$0..<($0 + width)])) }
            return holds ? .withheld : words
        }
        return OAuthRefusal(error: hidden(error), description: description.map(hidden))
    }

    /// `text` as RFC 6749 lets an `error` or an `error_description` be written, %x20-21, %x23-5B and %x5D-7E, with
    /// any other character as `?`, and cut to `bound`.
    private static func kept(_ text: String, bound: Int) -> String {
        var bytes: [UInt8] = []
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x20...0x21, 0x23...0x5b, 0x5d...0x7e:
                bytes.append(UInt8(scalar.value))
            default:
                bytes.append(UInt8(ascii: "?"))
            }
            if bytes.count > bound { break }
        }
        if bytes.count > bound {
            bytes = Array(bytes.prefix(bound - 3)) + Array("...".utf8)
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
