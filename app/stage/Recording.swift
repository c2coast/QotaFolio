#if DEBUG
import Foundation
import Kit
import QotaFolioModel

/// A recording: the app's world at one moment, read from `recordings/usage/<name>/`, for the stage to
/// run the real wiring on.
///
/// The folder holds `recording.json`, the answer files it names, `says.txt`, what each card and the
/// batteries say, worked by hand, and `legacy/` when the world holds version 1.0.0's files.
/// `recording.json` holds the moment and its zone; each account by a made-up name: its provider, whether
/// it is hidden, its sign-in or none, its history as a few points of each limit, and the answers its
/// requests are given, in order, for each endpoint; the sign-ins the Keychain holds that no account names;
/// and the answers of a sign-in. Every time in it is the zone's own clock, written `2026-11-26 14:05`. A
/// token is letters, digits, dots and hyphens, so that it reads the same in a header, a JSON body and a
/// form.
public nonisolated struct Recording: Sendable {
    public let name: String
    public let moment: Date
    public let zone: TimeZone
    public let accounts: [Account]
    /// The sign-ins the Keychain holds that no account names, each under a name of its own.
    public let unnamedSignIns: [Unnamed]
    /// Version 1.0.0's files, `legacy/` in the folder, which the migration reads in place of the App
    /// Group's folder. A recording without the folder is a Mac 1.0.0 never ran on.
    public let legacyFiles: URL
    /// The answers for a request that names no account of the recording: a sign-in, and what the
    /// account it adds is asked after.
    public let signInAnswers: [ProviderTransportEndpoint: [Player.Answer]]

    public struct Account: Sendable {
        public let name: String
        public let provider: AccountProvider
        public let hidden: Bool
        /// None: the account has no sign-in, so the vault finds none and the account needs one.
        public let signIn: SignIn?
        public let history: [SentReading]
        public let answers: [ProviderTransportEndpoint: [Player.Answer]]
    }

    /// A sign-in in the Keychain that no account names, as 1.0.0's list leaves one when it is lost.
    public struct Unnamed: Sendable {
        public let name: String
        public let provider: AccountProvider
        public let signIn: SignIn
    }

    public struct SignIn: Sendable {
        public let access: String
        public let refresh: String
        /// The provider's own id for the account, for a provider whose grant carries one.
        public let account: String?
        public let received: Date
        public let expires: Date?
    }

    /// What a recording cannot be, said with the file and the place in it.
    public struct Unreadable: Error, CustomStringConvertible {
        public let description: String
    }

    /// Reads the recording in this folder, whose name is the recording's.
    public static func read(folder: URL) throws -> Recording {
        let name = folder.lastPathComponent
        let file = folder.appending(path: "recording.json")
        let form: RecordingForm
        do {
            form = try JSONDecoder().decode(RecordingForm.self, from: try Data(contentsOf: file))
        } catch let error as DecodingError {
            throw Unreadable(description: "\(file.path): \(Self.say(error))")
        } catch {
            throw Unreadable(description: "\(file.path) does not read: \(error.localizedDescription)")
        }
        guard let zone = TimeZone(identifier: form.zone) else {
            throw Unreadable(description: "\(file.path): zone: \(form.zone) is no time zone")
        }
        let times = RecordingTimes(zone: zone, file: file)
        let moment = try times.date(form.moment, at: "moment")
        var tokens = Set<String>()
        func provider(_ word: String, at place: String) throws -> AccountProvider {
            guard let provider = AccountProvider(rawValue: word) else {
                throw Unreadable(description: "\(file.path): \(place).provider: \(word) is no provider")
            }
            return provider
        }
        func signIn(_ signIn: RecordingForm.SignIn, at place: String) throws -> SignIn {
            for token in [signIn.access, signIn.refresh] {
                guard token.wholeMatch(of: /[A-Za-z0-9.\-]+/) != nil, tokens.insert(token).inserted else {
                    throw Unreadable(description: "\(file.path): \(place).signIn: \(token) is no token of its own")
                }
            }
            return SignIn(access: signIn.access, refresh: signIn.refresh, account: signIn.account,
                          received: try times.date(signIn.received, at: "\(place).signIn.received"),
                          expires: try signIn.expires.map { try times.date($0, at: "\(place).signIn.expires") })
        }
        let accounts = try form.accounts.enumerated().map { index, account in
            let place = "accounts[\(index)] (\(account.name))"
            let provider = try provider(account.provider, at: place)
            let signIn = try account.signIn.map { try signIn($0, at: place) }
            let id = StageAccount.id(recording: name, account: account.name)
            return Account(
                name: account.name, provider: provider, hidden: account.hidden ?? false, signIn: signIn,
                history: try account.history.map { try $0.readings(of: Kit.AccountID(id.rawValue.uuidString), times, at: "\(place).history") } ?? [],
                answers: try Self.answers(account.answers ?? [:], in: folder, file: file, at: "\(place).answers"))
        }
        let unnamed = try (form.unnamedSignIns ?? []).enumerated().map { index, unnamed in
            let place = "unnamedSignIns[\(index)] (\(unnamed.name))"
            return Unnamed(name: unnamed.name, provider: try provider(unnamed.provider, at: place), signIn: try signIn(unnamed.signIn, at: place))
        }
        guard Set(accounts.map(\.name) + unnamed.map(\.name)).count == accounts.count + unnamed.count else {
            throw Unreadable(description: "\(file.path): accounts: two accounts or unnamed sign-ins have one name")
        }
        return Recording(name: name, moment: moment, zone: zone, accounts: accounts, unnamedSignIns: unnamed,
                         legacyFiles: folder.appending(path: "legacy", directoryHint: .isDirectory),
                         signInAnswers: try Self.answers(form.signIn?.answers ?? [:], in: folder, file: file, at: "signIn.answers"))
    }

    private static func answers(_ form: [String: [RecordingForm.WrittenAnswer]], in folder: URL, file: URL, at place: String) throws
        -> [ProviderTransportEndpoint: [Player.Answer]] {
        try form.reduce(into: [:]) { answers, entry in
            guard let endpoint = ProviderTransportEndpoint.named(entry.key) else {
                let names = ProviderTransportEndpoint.all.map(\.description).joined(separator: ", ")
                throw Unreadable(description: "\(file.path): \(place): \(entry.key) is no endpoint. The endpoints are \(names).")
            }
            guard !entry.value.isEmpty else { throw Unreadable(description: "\(file.path): \(place).\(entry.key) holds no answer") }
            answers[endpoint] = try entry.value.enumerated().map { index, answer in
                try answer.answer(in: folder, at: "\(file.path): \(place).\(entry.key)[\(index)]")
            }
        }
    }

    private static func say(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined().drop { $0 == "." }.description
        }
        return switch error {
        case .keyNotFound(let key, let context): "\(path(context)): \(key.stringValue) is missing"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            "\(path(context)): \(context.debugDescription)"
        @unknown default: "\(error)"
        }
    }
}

/// The zone's own clock, as a recording writes it.
nonisolated struct RecordingTimes: Sendable {
    let zone: TimeZone
    let file: URL

    func date(_ text: String, at place: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        throw Recording.Unreadable(description: "\(file.path): \(place): \(text) is no time. Write 2026-11-26 14:05, on the zone's clock.")
    }
}

/// `recording.json` as written.
nonisolated struct RecordingForm: Decodable {
    let moment: String
    let zone: String
    let accounts: [Account]
    let unnamedSignIns: [UnnamedSignIn]?
    let signIn: SignInLane?

    /// A sign-in the Keychain holds that no account of the store names.
    struct UnnamedSignIn: Decodable {
        let name: String
        let provider: String
        let signIn: SignIn
    }

    struct Account: Decodable {
        let name: String
        let provider: String
        let hidden: Bool?
        let signIn: SignIn?
        let history: History?
        let answers: [String: [WrittenAnswer]]?
    }

    struct SignIn: Decodable {
        let access: String
        let refresh: String
        let account: String?
        let received: String
        let expires: String?
    }

    struct SignInLane: Decodable {
        let answers: [String: [WrittenAnswer]]
    }

    /// One answer: a status with its headers and a body, inline or in a file of the folder; a
    /// transport error by name; or a hold that never answers.
    struct WrittenAnswer: Decodable {
        let status: Int?
        let headers: [String: String]?
        let body: Body?
        let file: String?
        let error: String?
        let hold: Bool?

        func answer(in folder: URL, at place: String) throws -> Player.Answer {
            switch (status, error, hold) {
            case (let status?, nil, nil):
                let body: Data
                switch (self.body, file) {
                case (let inline?, nil): body = inline.bytes
                case (nil, let file?):
                    do { body = try Data(contentsOf: folder.appending(path: file)) } catch {
                        throw Recording.Unreadable(description: "\(place).file: \(file) does not read in \(folder.path)")
                    }
                case (nil, nil): body = Data()
                case (_?, _?): throw Recording.Unreadable(description: "\(place): an answer has a body or a file, not both")
                }
                return .reply(status: status, headers: headers ?? [:], body: body)
            case (nil, let name?, nil):
                guard let failure = Player.Answer.Failure(rawValue: name) else {
                    let names = Player.Answer.Failure.allCases.map(\.rawValue).joined(separator: ", ")
                    throw Recording.Unreadable(description: "\(place).error: \(name) is no transport error. The errors are \(names).")
                }
                return .failure(failure)
            case (nil, nil, true?):
                return .hold
            default:
                throw Recording.Unreadable(description: "\(place): an answer is a status, an error or a hold, and one of them")
            }
        }
    }

    /// A body written inline: a JSON value, sent as its JSON, or a string, sent as its text.
    struct Body: Decodable {
        let bytes: Data

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) {
                bytes = Data(text.utf8)
            } else {
                let json = try value.decode(RecordingJSON.self)
                bytes = try JSONSerialization.data(withJSONObject: json.object, options: [.sortedKeys, .fragmentsAllowed])
            }
        }
    }
}

/// Any JSON value, read so it can be written again.
nonisolated enum RecordingJSON: Decodable {
    case null, bool(Bool), number(Double), string(String), array([RecordingJSON]), object([String: RecordingJSON])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let bool = try? value.decode(Bool.self) { self = .bool(bool) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else if let array = try? value.decode([RecordingJSON].self) { self = .array(array) }
        else { self = .object(try value.decode([String: RecordingJSON].self)) }
    }

    var object: Any {
        switch self {
        case .null: NSNull()
        case .bool(let bool): bool
        case .number(let number): number.rounded() == number && abs(number) < 1e15 ? Int(number) as Any : number
        case .string(let string): string
        case .array(let array): array.map(\.object)
        case .object(let object): object.mapValues(\.object)
        }
    }
}
#endif
