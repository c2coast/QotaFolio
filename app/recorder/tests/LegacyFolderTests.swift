import Foundation
import Kit
@testable import Store
import Testing

/// A removed account taken out of one folder of version 1.0.0's files. What is expected of each file is what 1.0.0 itself
/// wrote for the accounts that remain, in `FirstVersionFiles`.
@Suite("An account taken out of version 1.0.0's files")
struct LegacyFolderTests {
    typealias Files = FirstVersionFiles
    static let cafe = AccountID(Files.cafe)

    static func folder(_ files: Files.Files) throws -> URL {
        let folder = try LegacyFolder().folder
        try Files.write(files, into: folder)
        return folder
    }

    /// Which file is at each path and when it was last written. Any write changes one or the other.
    static func written(_ folder: URL) throws -> [String: String] {
        try Dictionary(uniqueKeysWithValues: FileManager.default.contentsOfDirectory(atPath: folder.path).map { name in
            let found = try FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path)
            return (name, "\(found[.systemFileNumber]!) \((found[.modificationDate] as! Date).timeIntervalSince1970)")
        })
    }

    @Test("Each file is, byte for byte, what 1.0.0 wrote for the other accounts, under its old permissions, the forecast file and the leftover copies are gone, and nothing is written twice")
    func threeAccounts() throws {
        let folder = try Self.folder(Files.group.merging(Files.leftovers.map { ($0, Files.catalog) }) { $1 })
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Files.read(folder) == Files.groupAfter)
        for name in Files.groupAfter.keys {
            #expect(try FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path)[.posixPermissions] as? Int == 0o600)
        }
        let first = try Self.written(folder)
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Self.written(folder) == first)
    }

    @Test("A snapshot's 43.1 is still 43.1, byte for byte, after another account is removed")
    func theNumbersStay() throws {
        let folder = try Self.folder(["usage-snapshots.json": Files.snapshots])
        try Recorder.forget(Self.cafe, in: folder)
        let after = try #require(try Files.read(folder)["usage-snapshots.json"])
        #expect(after.contains(#""severity":"warning","usedPercent":43.1}"#))
        #expect(after.contains(#""usedPercent":0.30000000000000004}"#))
        #expect(after == Files.snapshotsAfter)
    }

    @Test("The accounts removed one after another, in any order, leave the emptied files that 1.0.0 writes, and the catalog is still there",
          arguments: [["A", "B", "C"], ["C", "B", "A"], ["B", "C", "A"]])
    func oneAfterAnother(_ order: [String]) throws {
        let folder = try Self.folder(Files.group)
        for last in order { try Recorder.forget(AccountID("00000000-0000-4000-8000-00000000000\(last)"), in: folder) }
        #expect(try Files.read(folder) == ["catalog.json": Files.emptied, "usage-history.json": Files.emptied, "usage-snapshots.json": Files.emptied])
    }

    @Test("In a folder that does not hold the account only the forecast file goes, and a folder that is not there is not made")
    func notHeld() throws {
        let folder = try Self.folder(Files.group)
        let before = try Self.written(folder).filter { $0.key != "recommendation.json" }
        try Recorder.forget(AccountID("00000000-0000-4000-8000-00000000000D"), in: folder)
        #expect(try Self.written(folder) == before)

        let none = try LegacyFolder()
        try Recorder.forget(Self.cafe, in: none.folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: none.root.path) == [])
    }

    @Test("In a folder that cannot be written every file stays whole and the failure is said, and the next try finishes it")
    func aLockedFolder() throws {
        let folder = try Self.folder(Files.group)
        try Files.lock([folder], true)
        defer { try? Files.lock([folder], false) }
        #expect(throws: (any Error).self) { try Recorder.forget(Self.cafe, in: folder) }
        #expect(try Files.read(folder) == Files.group)

        try Files.lock([folder], false)
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Files.read(folder) == Files.groupAfter)
    }

    /// 1.0.0 takes a book that it cannot decode for an empty one: `UsageHistoryWriter.book` at the tag goes on with an empty
    /// book after every reading but an obstructed one, and its next write replaces the file. A missing book is the same to it.
    @Test("A book that names the account and is not a book is deleted, the other files are cleaned, and one that does not name it stays",
          arguments: ["usage-history.json", "usage-snapshots.json"])
    func aBrokenBook(name: String) throws {
        let broken = String(try #require(Files.group[name]).dropLast())
        let folder = try Self.folder(Files.group.merging([name: broken]) { $1 })
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Files.read(folder) == Files.groupAfter.filter { $0.key != name })

        let other = try Self.folder([name: "not a book"])
        try Recorder.forget(Self.cafe, in: other)
        #expect(try Files.read(other) == [name: "not a book"])
    }

    @Test("A catalog that names the account and is not a catalog stays whole and the failure is said, and the books are cleaned all the same")
    func aBrokenCatalog() throws {
        let broken = String(Files.catalog.dropLast())
        let folder = try Self.folder(Files.group.merging(["catalog.json": broken]) { $1 })
        #expect(throws: (any Error).self) { try Recorder.forget(Self.cafe, in: folder) }
        #expect(try Files.read(folder) == Files.groupAfter.merging(["catalog.json": broken]) { $1 })
    }

    /// Worked by hand: C, D and A had the places 0, 2 and 3 and keep that order. 1.0.0 lists accounts by their places,
    /// whatever the file's order.
    @Test("In a catalog whose rows are not in the order of their places, the places that remain keep their order, and the rows theirs")
    func placesOutOfTheFilesOrder() throws {
        func catalog(_ rows: [(String, Int)]) -> String {
            let rows = rows.map { #"{"displayOrder":\#($1),"id":{"rawValue":"00000000-0000-4000-8000-00000000000\#($0)"},"name":"\#($0)"}"# }
            return #"{"accounts":[\#(rows.joined(separator: ","))],"schemaVersion":1}"#
        }
        let folder = try Self.folder(["catalog.json": catalog([("A", 3), ("B", 1), ("C", 0), ("D", 2)])])
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Files.read(folder) == ["catalog.json": catalog([("A", 2), ("C", 0), ("D", 1)])])
    }

    @Test("A file that the app may not read is a failure, not a file that does not name the account")
    func aFileThatCannotBeRead() throws {
        let folder = try Self.folder(Files.group)
        let book = folder.appending(path: "usage-history.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: book)
        #expect(throws: (any Error).self) { try Recorder.forget(Self.cafe, in: folder) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: book)
        #expect(try Files.read(folder)["usage-history.json"] == Files.trace)
    }

    @Test("A link in a file's place is left alone, and so is what it points at")
    func aLink() throws {
        let folder = try Self.folder([:]), elsewhere = try Self.folder(Files.group)
        for name in Files.group.keys {
            try FileManager.default.createSymbolicLink(at: folder.appending(path: name), withDestinationURL: elsewhere.appending(path: name))
        }
        try Recorder.forget(Self.cafe, in: folder)
        #expect(try Files.read(folder) == Files.group)
        #expect(try Files.read(elsewhere) == Files.group)
    }
}
