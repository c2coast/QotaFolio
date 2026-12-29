import Foundation
import Kit
import QotaFolioCore
@testable import QotaFolioKit
import Testing

/// The reader of a recording, on the repository's own and on folders written by the test.
struct RecordingTests {
    @Test func `two-accounts reads as written: its moment, its zone, its accounts and their answers`() throws {
        let recording = try Recording.read(folder: Recordings.folder("two-accounts"))
        #expect(recording.name == "two-accounts")
        #expect(recording.moment == Script.moment)
        #expect(recording.zone.identifier == "America/New_York")
        #expect(recording.accounts.map(\.name) == ["work", "home"])
        #expect(recording.accounts.map(\.provider) == [.anthropic, .anthropic])
        #expect(recording.accounts[0].signIn?.access == "work.access")
        // Thu 26 Nov 22:00 in New York is 03:00 UTC on the Friday, 7 h 55 min after the moment.
        #expect(recording.accounts[0].signIn?.expires == Script.moment.addingTimeInterval(28_500))
        let usage = try #require(recording.accounts[0].answers[.anthropicUsage])
        let file = try Data(contentsOf: Recordings.folder("two-accounts").appending(path: "answers/work-usage.json"))
        #expect(usage == [.reply(status: 200, headers: [:], body: file)])
        #expect(recording.signInAnswers.isEmpty)
    }

    @Test func `a history is a poll every 30 minutes on the line between its points`() throws {
        let recording = try Recording.read(folder: Recordings.folder("two-accounts"))
        let work = recording.accounts[0].history, home = recording.accounts[1].history
        // Fri 20 Nov 13:00 to Thu 26 Nov 14:00 is 145 hours: 290 steps of 30 minutes, 291 polls.
        #expect(work.count == 291)
        // Fri 20 Nov 13:00 in New York is 18:00 UTC, 6 days and 1 hour before Thu 19:00 UTC.
        let start = Script.moment.addingTimeInterval(-(6 * 86_400 + 3_600 + 300))
        #expect(work.first?.at == start)
        #expect(work.first?.limits.map(\.used) == [0, 0])
        #expect(work.last?.limits.map(\.used) == [58, 31])
        // 72 of the 145 hours in, Mon 23 Nov 13:00, the week reads 58 x 72 / 145 = 28.8.
        let monday = try #require(work.first { $0.at == start.addingTimeInterval(72 * 3_600) })
        #expect(abs(monday.limits[0].used - 28.8) < 1e-9)
        #expect(monday.limits.map(\.kind) == [.week, .modelWeek("Fable")])
        // Both reset Fri 27 Nov 13:00 in New York, 22 h 55 min after the moment.
        #expect(monday.limits.map(\.resets) == [Script.moment.addingTimeInterval(82_500), Script.moment.addingTimeInterval(82_500)])
        // home: Sat 21 Nov 09:00 to Thu 26 Nov 14:00 is 125 hours, 251 polls, and its last three
        // hours climb from 60 to 72: at 12:30 it reads 66.
        #expect(home.count == 251)
        let halfway = try #require(home.first { $0.at == Script.moment.addingTimeInterval(-(95 * 60)) })
        #expect(abs(halfway.limits[0].used - 66) < 1e-9)
    }

    @Test(arguments: [
        (#""answers": { "nowhere": [{ "status": 200 }] }"#, "nowhere is no endpoint"),
        (#""answers": { "anthropic.usage": [{ "status": 200, "error": "timedOut" }] }"#, "a status, an error or a hold"),
        (#""answers": { "anthropic.usage": [{ "error": "busy" }] }"#, "busy is no transport error"),
        (#""answers": { "anthropic.usage": [{ "status": 200, "file": "missing.json" }] }"#, "missing.json does not read"),
        (#""history": { "every": 30, "limits": { "fortnight": { "used": [["2026-11-26 14:00", 1]] } } }"#, "a limit is week, session"),
        (#""history": { "every": 30, "limits": { "week": { "used": [["26 Nov 14:00", 1]] } } }"#, "26 Nov 14:00 is no time"),
        (#""signIn": { "access": "work access", "refresh": "r", "received": "2026-11-26 09:00" }"#, "work access is no token of its own"),
    ])
    func `a recording that cannot be read says where and why`(field: String, says: String) throws {
        let folder = try Recordings.written(#"{ "moment": "2026-11-26 14:05", "zone": "America/New_York", "accounts": [{ "name": "work", "provider": "anthropic", \#(field) }] }"#)
        defer { try? FileManager.default.removeItem(at: folder) }
        let error = try #require(throws: Recording.Unreadable.self) { try Recording.read(folder: folder) }
        #expect(error.description.contains(says))
        #expect(error.description.contains("recording.json"))
    }

    @Test func `a lane is the release's identifier, dev, and a name of lower-case letters and digits`() {
        #expect(Lane.name(of: "net.c2coast.QotaFolio.dev.verify") == "verify")
        #expect(Lane.name(of: "net.c2coast.QotaFolio.dev.b2") == "b2")
        #expect(Lane.name(of: "net.c2coast.QotaFolio.dev") == nil)
        #expect(Lane.name(of: "net.c2coast.QotaFolio") == nil)
        #expect(Lane.name(of: "net.c2coast.QotaFolio.dev.Verify") == nil)
        #expect(Lane.name(of: "net.c2coast.QotaFolio.dev.verify.more") == nil)
        #expect(Lane.name(of: "com.example.QotaFolio.dev.verify") == nil)
    }

    @Test func `an account's id is made from the recording's name and its own, the same at every launch`() {
        let work = StageAccount.id(recording: "two-accounts", account: "work")
        #expect(work == StageAccount.id(recording: "two-accounts", account: "work"))
        #expect(work != StageAccount.id(recording: "two-accounts", account: "home"))
        #expect(work != StageAccount.id(recording: "another", account: "work"))
        // A UUID of version 8 and the RFC's variant: the 13th hex digit is 8, the 17th one of 8 to b.
        let text = Array(work.rawValue.uuidString.replacingOccurrences(of: "-", with: ""))
        #expect(text[12] == "8")
        #expect("89AB".contains(text[16]))
    }
}

/// The repository's recordings, and recordings a test writes.
enum Recordings {
    static func folder(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../recordings/usage/\(name)").standardizedFileURL
    }

    static func written(_ json: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "recording-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: folder.appending(path: "recording.json"))
        return folder
    }
}
