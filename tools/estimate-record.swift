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
    /// The estimates whose work has ended. The app's store holds none yet.
    var ended: [EndedEstimate] = []
    var files: [String: NamedFiles.Found] = [:]

    func answer(_ takeoff: Takeoff) -> String {
        let estimate = Estimate(of: takeoff, files: NamedFiles(files), session: session, runs: runs, record: record, ended: ended, at: now)
        return EstimateText.text(estimate, on: shown)
    }

    /// Two layouts of one work, the first and as changed. When only one of them says sizes, the one paragraph that says so.
    func answer(_ takeoff: Takeoff, beside changed: Takeoff) -> String {
        do {
            return ComparisonText.text(try Comparison(of: takeoff, beside: changed, files: NamedFiles(files), session: session, runs: runs, record: record, ended: ended, at: now), on: shown)
        } catch {
            return "\(error)"
        }
    }

    /// What the lines without a size are measured against, or nil when there is none and the layout is to be priced.
    ///
    /// - `first`: the layout that this one is a change of.
    func yardsticks(_ takeoff: Takeoff, beside first: Takeoff?) -> String? {
        Yardsticks(of: takeoff, beside: first, files: NamedFiles(files), session: session, runs: runs, record: record, at: now).map(YardstickText.text)
    }

    /// The estimate that a session made at a moment, asked for again now: as it stands while its work runs, or beside what the work took
    /// when that has ended. It is made again from what had ended before that moment, because nothing keeps an estimate yet.
    func answer(_ takeoff: Takeoff, since moment: Date, of loop: String, isOver: Bool) -> String {
        var past = record
        past.runs.removeAll { $0.endedAt > moment }
        let before = runs.filter { $0.endedAt <= moment }
        let estimate = Estimate(of: takeoff, files: NamedFiles(files), session: session, runs: before, record: past, ended: ended, at: moment)
        return EstimateReadingText.text(KeptEstimate(estimate, by: loop, runs: before), by: loop, layout: takeoff, runs: runs, record: record, ended: ended, overAt: isOver ? now : nil, on: shown)
    }

    private var shown: EstimateAccounts {
        EstimateAccounts(accounts, hidden: hidden, readings: readings, askings: askings, record: record,
                         words: TimeWords(timeZone: zone, now: now), sessionWeek: sessionWeek)
    }

    // MARK: - The app's store

    /// The store as `qota usage` reads it, now, and the files a layout names as they lie on the disk. None is opened. It
    /// lists the accounts that the person hid too, because which those are is in the app's preferences and not in the store.
    ///
    /// - `moment`: when an estimate was made that is asked for again. The record then goes back to thirty days before it.
    init(store: URL, naming paths: Set<String>, since moment: Date?) async throws {
        let recorder = try Self.opened(store), since = min(now, moment ?? now).addingTimeInterval(-WorkRecord.window)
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
        let recorder = try opened(record)
        let runs = try await recorder.runs(since: .distantPast), agentRuns = try await recorder.work(since: .distantPast).runs
        try recorder.close()
        return EstimateScore(runs: runs, agentRuns: agentRuns)
    }

    private static func opened(_ store: URL) throws -> Recorder {
        do {
            return try Recorder(readingOnly: store)
        } catch {
            EstimateTool.fail("\(store.path) did not open: \(error). The app's own store opens whether the app runs or not. A copy of its main file needs the -wal and -shm files beside it.\n")
        }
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
    ///
    /// `ended`, which a record can leave out, is the estimates whose work has ended, oldest first: the units that each said and took, and the two
    /// ends of the range that it printed, in times what it said.
    ///
    /// `begun` is what came after: a moment, what each account reads then, and the runs since. It is read when an estimate is asked
    /// for again, and no answer without that knows of it.
    init(madeUp file: URL, isAskedAgain: Bool = false) throws {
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
            readings.append(one.readings.map { one.read($0, at: now) })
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
        let estimates = said.ended ?? []
        ended = estimates.enumerated().compactMap { place, one in
            EndedEstimate(endedAt: ago(Double(estimates.count - place)), said: one.said, took: one.took, ends: one.low...one.high)
        }
        if isAskedAgain, let begun = said.begun { go(on: begun, said.accounts) }
    }

    /// Moves on to the moment that `begun` says.
    private mutating func go(on begun: MadeUp.Begun, _ accounts: [MadeUp.Person]) {
        now = begun.now
        for (place, one) in accounts.enumerated() {
            if let read = begun.readings[one.name] { readings[place].append(one.read(read, at: now)) }
        }
        record.readings = readings.map { $0.map(\.reading) }
        runs = (runs + begun.runs.enumerated().flatMap { $1.runs("begun-\($0)", now: now) }).sorted { ($0.endedAt, $0.turn) < ($1.endedAt, $1.turn) }
    }

    private struct MadeUp: Decodable {
        let now: Date, zone: String
        let session: Session?
        let accounts: [Person]
        let files: [String: NamedFiles.Found]
        let runs: [Runs], agentRuns: [Rows]
        let ended: [Ended]?
        let begun: Begun?

        struct Ended: Decodable { let said: Double, took: Double, low: Double, high: Double }
        struct Begun: Decodable { let now: Date, readings: [String: Person.Read], runs: [Runs] }
        struct Session: Decodable { let model: String, effort: String, context: Int }
        struct Person: Decodable {
            let name: String, hidden: Bool?, isSessions: Bool?, resets: Date, sessionResets: Date?
            let readings: [Read], spend: [Spend]
            struct Read: Decodable { let ago: Double, week: Double, fable: Double?, session: Double? }
            struct Spend: Decodable { let ago: Double, model: String, units: Double }

            func read(_ read: Read, at now: Date) -> SentReading {
                var limits = [SentReading.Limit(kind: .week, used: read.week, resets: resets)]
                if let fable = read.fable { limits.append(.init(kind: .modelWeek("Fable"), used: fable, resets: resets)) }
                if let session = read.session { limits.append(.init(kind: Limit.Kind(model: nil, period: .session), used: session, resets: sessionResets)) }
                return SentReading(account: AccountID(name), at: now.addingTimeInterval(-60 * read.ago), limits: limits)
            }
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
        /// How the turn ended, an answer when nothing is said. `running` for one that has not.
        let outcome: String?
        /// One message to so many of the agents after they had reported.
        let asked: Asked?
        struct Asked: Decodable { let agents: Int, requests: Int, last: Int, tokens: [Int], parentAtStart: Int?, parentAtEnd: Int? }

        func runs(_ name: String, now: Date) -> [Run] {
            let conversation = conversation ?? "c"
            return (0..<agents).flatMap { k in
                let start = now.addingTimeInterval(60 * (Double(k / (atOnce ?? 1)) * (apart ?? 60) - ago)), isMain = kind == "main"
                func run(_ turn: Int, _ opened: Run.Opened, _ requests: Int, _ first: Int, _ last: Int, _ tokens: [Int], after: Double) -> Run {
                    Run(turn: "\(name)-\(k)-\(turn)", agent: isMain ? conversation : "\(name)-\(k)", conversation: conversation, parent: isMain ? nil : parent ?? conversation,
                        kind: Run.Kind(rawValue: kind)!, type: type, workflow: kind == "workflow" ? name : nil, background: background, opened: opened, whole: true,
                        model: model, effort: effort, startedAt: start.addingTimeInterval(60 * after), endedAt: start.addingTimeInterval(60 * (after + minutes)),
                        outcome: outcome == "running" ? nil : outcome.flatMap(Run.Outcome.init) ?? .answer, requests: requests, first: first, last: last,
                        tokens: Run.Tokens(input: tokens[0], written5m: tokens[1], written1h: tokens[2], read: tokens[3], output: tokens[4]), answerChars: answerChars,
                        parentAtStart: turn == 0 ? parentAtStart : asked?.parentAtStart, parentAtEnd: turn == 0 ? parentAtEnd : asked?.parentAtEnd, briefChars: turn == 0 ? briefChars : nil)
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
