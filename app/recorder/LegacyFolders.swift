import Foundation
import Kit

/// What the app changes in the folders of files that version 1.0.0, and the sandboxed builds before it, left on a Mac: it
/// takes out the email addresses at each opening, and an account when a person removes it. Nothing else there changes, so
/// 1.0.0 put back reads every account and reading of the accounts that remain.
///
/// Only regular files are changed: 1.0.0 never read a link. A file's new bytes go into a fresh file beside it, under its
/// permissions, and take its place once they are on the disk, so a failure leaves the old file whole. Nothing is ever
/// created in a folder that holds nothing to change.
nonisolated extension Recorder {
    /// Takes the email addresses out of the `catalog.json` in this folder: the app keeps no address beside an account.
    ///
    /// Only the launch calls it, on the Mac's own folders and at each opening, because 1.0.0 put back writes the
    /// address of the next sign-in into its folder. It writes nothing when there is no address to take out, and leaves
    /// alone what is not a catalog.
    public static func forgetAddresses(in folder: URL) throws {
        try rewrite("catalog.json", in: folder, LegacyCatalog.withoutAddresses)
    }

    /// Takes a removed account out of a folder: its entry in `catalog.json` and in the two books of history, the forecast
    /// file, and the copies that a write left behind.
    ///
    /// `catalog.json` stays even when it holds no account. 1.0.0 takes a missing one for a Mac that it has not moved to this
    /// folder yet, and copies the older folder's accounts and books back in.
    ///
    /// `recommendation.json` is deleted whole. It holds each account's name and what 1.0.0 forecast of it, and one time for
    /// all of them, `nextReviewAt`, which cannot be worked out again without the account. 1.0.0 writes it anew at its first
    /// forecast, and its `qota` prints the accounts without it.
    ///
    /// A book that names the account and is not a book is deleted, because the account cannot be cut out of it. 1.0.0 loses
    /// nothing by that: it takes a book that it cannot read for an empty one, and writes a new one over it. A catalog like
    /// that stays whole and is a failure, because it is the list of the accounts, which 1.0.0 does not write anew.
    ///
    /// Each file is tried whatever happened to the one before it, and the first failure is thrown at the end. `note` hears of
    /// each file that still names the account, and of each book that was deleted as damaged.
    public static func forget(_ account: AccountID, in folder: URL, note: (OldFile) -> Void = { _ in }) throws {
        var failure: (any Error)?
        func attempt(_ name: String, _ step: () throws -> Void) {
            do {
                try step()
            } catch {
                failure = failure ?? error
                note(OldFile(name: name, reason: OldFile.reason(error), isDeleted: false))
            }
        }
        var names: [String] = []
        attempt("the folder") {
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {}
        }
        for name in names where name == "recommendation.json" || isLeftover(name) {
            let file = folder.appending(path: name)
            attempt(name == "recommendation.json" ? name : "a leftover copy") {
                if try permissions(ofRegular: file) != nil { try FileManager.default.removeItem(at: file) }
            }
        }
        attempt("catalog.json") { try rewrite("catalog.json", in: folder) { try LegacyRemoval.catalog($0, without: account) } }
        for book in ["usage-history.json", "usage-snapshots.json"] {
            attempt(book) {
                do {
                    try rewrite(book, in: folder) { try LegacyRemoval.book($0, without: account) }
                } catch let error as LegacyHistory.Unreadable {
                    try FileManager.default.removeItem(at: folder.appending(path: book))
                    note(OldFile(name: book, reason: OldFile.reason(error), isDeleted: true))
                }
            }
        }
        if let failure { throw failure }
    }

    /// What a removal could not do with one of these files, or did to it because it was damaged, for the log. It holds no path,
    /// no id and nothing of the file: a leftover copy is not named by its name, which has an id of its own in it.
    public struct OldFile: Hashable, Sendable {
        public let name: String
        public let reason: String
        /// The file was damaged and is deleted. Otherwise it is as it was, and the next run tries it again.
        public let isDeleted: Bool

        /// The system's words for the innermost cause, because the words around it name the file by its path.
        static func reason(_ error: any Error) -> String {
            if error is LegacyHistory.Unreadable { return "damaged" }
            if let refused = error as? Refused { return refused.description }
            var cause = error as NSError
            while let inner = cause.userInfo[NSUnderlyingErrorKey] as? NSError { cause = inner }
            return cause.domain == NSPOSIXErrorDomain ? String(cString: strerror(Int32(cause.code))) : "\(cause.domain) \(cause.code)"
        }
    }

    /// Whether this is the name of a copy that a write cut short left beside a file: 1.0.0's two, this app's, which
    /// `rewrite` makes, and the one macOS makes for 1.0.0's copy from the older folder, `catalog.json.sb-` and more.
    private static func isLeftover(_ name: String) -> Bool {
        (name.hasPrefix(".qotafolio-catalog-") || name.hasPrefix(".qotafolio-history-")) && name.hasSuffix(".tmp")
            || name.hasPrefix(freshPrefix)
            || ["catalog.json", "usage-history.json", "usage-snapshots.json"].contains { name.hasPrefix("\($0).sb-") }
    }

    private static let freshPrefix = ".catalog."

    /// A regular file's permissions, or nil when there is no file or it is a link or a folder. A folder that does not let the
    /// file be looked at throws, because the file may be there.
    private static func permissions(ofRegular file: URL) throws -> Any? {
        do {
            let found = try FileManager.default.attributesOfItem(atPath: file.path)
            return found[.type] as? FileAttributeType == .typeRegular ? found[.posixPermissions] : nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    /// Replaces a file of the folder with what `change` makes of its bytes, or leaves it as it is when that is nil.
    private static func rewrite(_ name: String, in folder: URL, _ change: (Data) throws -> Data?) throws {
        let file = folder.appending(path: name)
        guard let permissions = try permissions(ofRegular: file), let changed = try change(Data(contentsOf: file)) else { return }
        let fresh = folder.appending(path: freshPrefix + UUID().uuidString)
        do {
            guard FileManager.default.createFile(atPath: fresh.path, contents: nil, attributes: [.posixPermissions: permissions]) else {
                throw Refused(description: "the folder takes no new file")
            }
            let handle = try FileHandle(forWritingTo: fresh)
            defer { try? handle.close() }
            try handle.write(contentsOf: changed)
            guard fcntl(handle.fileDescriptor, F_FULLFSYNC) == 0, rename(fresh.path, file.path) == 0 else {
                throw Refused(description: "the file was not replaced: \(String(cString: strerror(errno)))")
            }
        } catch {
            try? FileManager.default.removeItem(at: fresh)
            throw error
        }
    }
}
