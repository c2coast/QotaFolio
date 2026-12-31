import Foundation
import Kit
import Store

/// Everything an estimate is worked out from but the layout: the record of work, the accounts, the moment, the session that
/// asks and the sizes of the files.
struct World {
    var now = Date(), zone = TimeZone.current
    var session: CallingSession?, sessionWeek: SessionWeek?
    var accounts: [Account] = [], hidden: [Account] = []
    var readings: [[SentReading]] = [], askings: [Asking] = []
    var record = WorkRecord(spend: [], runs: [], readings: []), runs: [Run] = []
    var files: [String: NamedFiles.Found] = [:]

    func answer(_ takeoff: Takeoff) -> String {
        let estimate = Estimate(of: takeoff, files: NamedFiles(files), session: session, runs: runs, record: record, at: now)
        return EstimateText.text(estimate, on: shown)
    }

    /// Two layouts of one work, the first and as changed. When only one of them says sizes, the one paragraph that says so.
    func answer(_ takeoff: Takeoff, beside changed: Takeoff) -> String {
        do {
            return ComparisonText.text(try Comparison(of: takeoff, beside: changed, files: NamedFiles(files), session: session, runs: runs, record: record, at: now), on: shown)
        } catch {
            return "\(error)"
        }
    }

    private var shown: EstimateAccounts {
        EstimateAccounts(accounts, hidden: hidden, readings: readings, askings: askings, record: record,
                         words: TimeWords(timeZone: zone, now: now), sessionWeek: sessionWeek)
    }

    // MARK: - The app's store

    /// The store as `qota usage` reads it, now, and the files a layout names as they lie on the disk. None is opened. It
    /// lists the accounts that the person hid too, because which those are is in the app's preferences and not in the store.
    init(store: URL, naming paths: Set<String>) async throws {
        let recorder = try Recorder(readingOnly: store), since = now.addingTimeInterval(-WorkRecord.window)
        guard case .held(let accounts) = try await recorder.accounts() else { EstimateTool.fail("\(store.path) holds no accounts\n") }
        self.accounts = accounts
        readings = try await recorder.recentReadings()
        askings = try await recorder.newestAskings()
        record = try await recorder.work(since: since)
        runs = try await recorder.runs(since: since)
        try recorder.close()
        sessionWeek = SessionWeek(environment: ProcessInfo.processInfo.environment["QOTA_SESSION_WEEK"])
        files = Dictionary(uniqueKeysWithValues: paths.map { ($0, Self.measured($0)) })
    }

    /// How near the engine comes on a record: every run it holds, whatever its age. A store needs no account for it.
    static func score(of record: URL) async throws -> EstimateScore {
        guard record.pathExtension == "sqlite" else {
            let world = try World(madeUp: record)
            return EstimateScore(runs: world.runs, agentRuns: world.record.runs)
        }
        let recorder = try Recorder(readingOnly: record)
        let runs = try await recorder.runs(since: .distantPast), agentRuns = try await recorder.work(since: .distantPast).runs
        try recorder.close()
        return EstimateScore(runs: runs, agentRuns: agentRuns)
    }

    private static func measured(_ path: String) -> NamedFiles.Found {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        func size(_ file: URL) -> Int? {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return values.fileSize
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return .missing }
        let url = URL(filePath: path)
        guard isFolder.boolValue else { return size(url).map(NamedFiles.Found.file) ?? .missing }
        var under: [String: Int] = [:]
        for case let file as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)! {
            if let size = size(file) { under[file.path] = size }
        }
        return .folder(under)
    }

    // MARK: - A record made up in JSON

    /// Every time in the file is in minutes before its `now`. An entry of `runs` with `agents` stands for so many alike, of
    /// which `atOnce` are out at the same time, each wave `apart` minutes after the one before. They are of the conversation `c`
    /// unless the entry names another.
    init(madeUp file: URL) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let said = try decoder.decode(MadeUp.self, from: Data(contentsOf: file))
        (now, zone) = (said.now, TimeZone(identifier: said.zone)!)
        session = said.session.flatMap { said in FanOut.Effort(rawValue: said.effort).flatMap { CallingSession(model: said.model, effort: $0, context: said.context) } }
        let now = said.now
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-60 * minutes) }
        for (order, one) in said.accounts.enumerated() {
            let account = Account(id: AccountID(one.name), provider: .anthropic, name: one.name, order: order, status: .connected, identity: nil)
            if one.hidden ?? false { hidden.append(account) } else { accounts.append(account) }
            if one.isSessions ?? false { sessionWeek = .resets(ResetTime(one.resets)) }
            readings.append(one.readings.map { read in
                var limits = [SentReading.Limit(kind: .week, used: read.week, resets: one.resets)]
                if let fable = read.fable { limits.append(.init(kind: .modelWeek("Fable"), used: fable, resets: one.resets)) }
                if let session = read.session { limits.append(.init(kind: Limit.Kind(model: nil, period: .session), used: session, resets: one.sessionResets)) }
                return SentReading(account: account.id, at: ago(read.ago), limits: limits)
            })
            record.spend += one.spend.map { SpentMinute(at: ago($0.ago), week: ResetTime(one.resets), model: $0.model, dollars: $0.units) }
        }
        record.spend.sort { $0.at < $1.at }
        record.readings = readings.map { $0.map(\.reading) }
        runs = said.runs.enumerated().flatMap { place, one in one.runs("run-\(place)", now: now) }.sorted { ($0.endedAt, $0.turn) < ($1.endedAt, $1.turn) }
        record.runs = said.agentRuns.enumerated().flatMap { place, one in
            (0..<one.agents).map { k in
                let end = ago(one.ago - Double(k))
                return AgentRun(agent: "old-\(place)-\(k)", model: one.model, effort: one.effort, startedAt: end.addingTimeInterval(-60 * one.minutes), endedAt: end, dollars: one.units)
            }
        }.sorted { $0.endedAt < $1.endedAt }
        files = said.files.mapValues { $0 }
    }

    private struct MadeUp: Decodable {
        let now: Date, zone: String
        let session: Session?
        let accounts: [Person]
        let files: [String: NamedFiles.Found]
        let runs: [Runs], agentRuns: [Rows]

        struct Session: Decodable { let model: String, effort: String, context: Int }
        struct Person: Decodable {
            let name: String, hidden: Bool?, isSessions: Bool?, resets: Date, sessionResets: Date?
            let readings: [Read], spend: [Spend]
            struct Read: Decodable { let ago: Double, week: Double, fable: Double?, session: Double? }
            struct Spend: Decodable { let ago: Double, model: String, units: Double }
        }
        struct Rows: Decodable { let agents: Int, model: String, effort: String?, ago: Double, minutes: Double, units: Double }
    }

    /// Turns alike, as the table `run` holds them.
    private struct Runs: Decodable {
        let agents: Int, atOnce: Int?, apart: Double?
        let kind: String, opened: String, type: String?, conversation: String?, parent: String?, background: Bool?
        let model: String, effort: String?, ago: Double, minutes: Double
        let requests: Int, first: Int, last: Int
        /// Read afresh, written for five minutes, written for an hour, read from the cache, and output.
        let tokens: [Int]
        let answerChars: Int?, briefChars: Int?, parentAtStart: Int?, parentAtEnd: Int?
        /// One message to so many of the agents after they had reported.
        let asked: Asked?
        struct Asked: Decodable { let agents: Int, requests: Int, last: Int, tokens: [Int] }

        func runs(_ name: String, now: Date) -> [Run] {
            let conversation = conversation ?? "c"
            return (0..<agents).flatMap { k in
                let start = now.addingTimeInterval(60 * (Double(k / (atOnce ?? 1)) * (apart ?? 60) - ago)), isMain = kind == "main"
                func run(_ turn: Int, _ opened: Run.Opened, _ requests: Int, _ first: Int, _ last: Int, _ tokens: [Int], after: Double) -> Run {
                    Run(turn: "\(name)-\(k)-\(turn)", agent: isMain ? conversation : "\(name)-\(k)", conversation: conversation, parent: isMain ? nil : parent ?? conversation,
                        kind: Run.Kind(rawValue: kind)!, type: type, workflow: kind == "workflow" ? name : nil, background: background, opened: opened, whole: true,
                        model: model, effort: effort, startedAt: start.addingTimeInterval(60 * after), endedAt: start.addingTimeInterval(60 * (after + minutes)),
                        outcome: .answer, requests: requests, first: first, last: last,
                        tokens: Run.Tokens(input: tokens[0], written5m: tokens[1], written1h: tokens[2], read: tokens[3], output: tokens[4]), answerChars: answerChars,
                        parentAtStart: turn == 0 ? parentAtStart : nil, parentAtEnd: turn == 0 ? parentAtEnd : nil, briefChars: turn == 0 ? briefChars : nil)
                }
                let launch = run(0, Run.Opened(rawValue: opened)!, requests, first, last, tokens, after: 0)
                guard let asked, k < asked.agents else { return [launch] }
                return [launch, run(1, .message, asked.requests, last, asked.last, asked.tokens, after: minutes + 1)]
            }
        }
    }
}

/// A file is its bytes, a folder its files with theirs, and a path that is not there is null.
extension NamedFiles.Found: @retroactive Decodable {
    public init(from decoder: any Decoder) throws {
        let one = try decoder.singleValueContainer()
        if one.decodeNil() {
            self = .missing
        } else if let bytes = try? one.decode(Int.self) {
            self = .file(bytes: bytes)
        } else {
            self = .folder(try one.decode([String: Int].self))
        }
    }
}
