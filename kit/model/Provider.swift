import Foundation

/// A provider, as its folder's `provider.json` says it is: what the store calls it, the names a person reads,
/// its mark, how often it is asked, and the addresses the app sends to for it.
///
/// Only the catalog makes one. `tools/gen` writes `Provider.all` into `Providers.swift` from the folders of
/// `providers/`, so a provider in hand is always one this build holds, with every fact its folder states. A
/// word from outside, a row of the store, a sign-in's item in the Keychain or a line of version 1.0.0's catalog,
/// becomes a provider through `init(rawValue:)`, and a word that no folder names is no provider: the code that reads
/// it refuses it there.
public struct Provider: RawRepresentable, Hashable, Sendable {
    /// What the store, version 1.0.0's files and a Keychain envelope call it, such as `anthropic`. It never
    /// changes, because a store and a Keychain item hold it.
    public let rawValue: String
    /// The name the app says, such as "Anthropic": in the list to add an account, in Settings, and in the
    /// sentence a card says aloud.
    public let name: String
    /// The product whose usage it is, such as "Claude", as `qota` says it.
    public let product: String
    /// The name of its mark in the app's asset catalog.
    public let mark: String
    public let pace: Pace
    /// Each address besides its usage request that the app sends to for it: its sign-in, its refresh and its
    /// revoke. The endpoint guard admits these and the usage requests, and nothing else.
    public let addresses: [Address]

    init(rawValue: String, name: String, product: String, mark: String, pace: Pace, addresses: [Address]) {
        (self.rawValue, self.name, self.product, self.mark, self.pace, self.addresses) = (rawValue, name, product, mark, pace, addresses)
    }

    /// The provider a folder names by this word, or none.
    public init?(rawValue: String) {
        guard let provider = Self.all.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = provider
    }

    /// The address its folder names by this name, such as `token`, or none.
    public func address(_ name: String) -> Address? {
        addresses.first { $0.name == name }
    }

    public static func == (a: Provider, b: Provider) -> Bool {
        a.rawValue == b.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }

    /// How often the Collector asks it, by how lately a person looked.
    public struct Pace: Hashable, Sendable {
        /// How long a reading stays fresh: an asking nobody waits for is not sent while the newest reading is
        /// younger.
        public let fresh: Duration
        /// The time between askings while the panel was opened in the last quarter hour, and in the last hour.
        /// Past the hour every provider is asked at the same pace.
        public let openedThisQuarterHour: Duration
        public let openedThisHour: Duration
    }

    /// An address the app sends to for a provider: its name in the provider's folder, such as `token`, the
    /// method, and the host and the path over HTTPS, with no port, query or fragment.
    public struct Address: Hashable, Sendable {
        public let name: String
        public let method: String
        public let host: String
        public let path: String

        /// The address over HTTPS. `tools/gen` admits only a host and a path that make one.
        public var url: URL {
            URL(string: "https://\(host)\(path)")!
        }
    }
}
