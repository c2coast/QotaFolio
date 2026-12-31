import Foundation

/// The body of a request to `POST /v1/estimate`, one JSON object, read strictly: a field that nothing reads, or that does not go with the others, refuses the
/// whole in one sentence, as `TakeoffReader` does for a layout.
///
/// - `layout` alone asks for the estimate of a body of work. `beside`, with a first `layout` of the same work and that one's `number` when it has one, sets the two beside
///   each other. `measure` asks what each line without a size is measured against. `files` says what the caller measured at the paths that the layouts name: a
///   file's bytes, a folder's files with theirs, or null for a path where nothing is.
/// - `agents` is a head-count in words, `6 opus high 60`.
/// - `number` asks again for a kept estimate. `over` says that its work is over, or with false that it is not. `layout` beside it gives the parts their ids.
/// - `agent`, beside any of these, is the agent that launches the work, when it is not the session's main loop.
public struct EstimateAsk: Sendable {
    typealias Refusal = Takeoff.Refusal

    enum Question: Sendable {
        case price(Takeoff, beside: First?, files: NamedFiles, isMeasured: Bool)
        case headCount(FanOut)
        case again(Int, isOver: Bool?, layout: Takeoff?)
    }

    /// The layout that another is a change of.
    struct First: Sendable { let layout: Takeoff, number: Int? }

    let question: Question
    public let agent: String?

    /// The kept estimates that it names.
    public var number: Int? {
        switch question {
        case .price(_, let first, _, _): first?.number
        case .headCount: nil
        case .again(let number, _, _): number
        }
    }

    public init(json: Data) throws(Takeoff.Refusal) {
        guard let value = try? JSONDecoder().decode(JSON.self, from: json), case .object(let object) = value else {
            throw Refusal("The request is not a JSON object. \(Self.form)")
        }
        let fields = Fields(at: "The request", object)
        try fields.know(["layout", "beside", "files", "measure", "agents", "number", "over", "agent"])
        agent = try fields.text("agent", "It is the id of the agent that launches the work.")
        /// Refuses what stands beside a field that it does not go with.
        func alone(_ key: String, with others: [String]) throws(Refusal) {
            guard let stranger = object.keys.sorted().first(where: { $0 != key && $0 != "agent" && !others.contains($0) }) else { return }
            throw Refusal("The request: \(stranger) does not go with \(key). \(others.isEmpty ? "\(key) stands alone." : "Beside \(key) there can be \(FitText.list(others)).")")
        }
        if object["number"] != nil {
            try alone("number", with: ["over", "layout"])
            question = .again(try Self.number(fields), isOver: try fields.truth("over"), layout: try object["layout"].map(Takeoff.init))
        } else if object["agents"] != nil {
            try alone("agents", with: [])
            do {
                question = .headCount(try FanOut(words: [try fields.required("agents", "It is a head-count in words, such as 6 opus high 60.")]))
            } catch let unreadable as FanOut.Unreadable {
                throw Refusal("The request: agents does not read as a head-count: \(unreadable.description)")
            } catch {
                throw error as! Refusal
            }
        } else if let layout = object["layout"] {
            try alone("layout", with: ["beside", "files", "measure"])
            question = .price(try Takeoff(layout), beside: try object["beside"].map(Self.first), files: try Self.files(fields), isMeasured: try fields.truth("measure") ?? false)
        } else {
            throw Refusal("The request asks for nothing. \(Self.form)")
        }
    }

    private static let form = #"It holds a layout, {"layout": {...}}, the number of a kept estimate, {"number": 12}, or a head-count, {"agents": "6 opus high 60"}."#

    private static func number(_ fields: Fields) throws(Refusal) -> Int {
        try fields.whole("number", most: 1_000_000_000_000, "It is the number that an estimate was given, such as 12.")!
    }

    private static func first(_ value: JSON) throws(Refusal) -> First {
        guard case .object(let object) = value else { throw Refusal(#"The request: beside is not an object. It holds the first layout and its number, such as {"number": 11, "layout": {...}}."#) }
        let fields = Fields(at: "The request", object)
        try fields.know(["number", "layout"], in: "beside")
        guard let layout = object["layout"] else { throw Refusal("The request: beside has no layout. It holds the first layout, because none is kept.") }
        let takeoff: Takeoff
        do { takeoff = try Takeoff(layout) } catch { throw Refusal("Of the first layout, in beside: \(error)") }
        return First(layout: takeoff, number: object["number"] == nil ? nil : try number(fields))
    }

    /// A size is held to a million million bytes, so that no sum of them is out of bounds.
    private static func files(_ fields: Fields) throws(Refusal) -> NamedFiles {
        let form = #"It says what is at each path: a file's bytes, a folder's files with theirs, or null, such as {"/work/a.md": 4120, "/work/b": {"/work/b/c.md": 90}, "/work/gone.md": null}."#
        guard let value = fields.values["files"] else { return NamedFiles([:]) }
        guard case .object(let object) = value else { throw fields.refusal("files", "is not an object", form) }
        func bytes(_ path: String, _ value: JSON) throws(Refusal) -> Int {
            guard let bytes = Fields.whole(value, most: 1_000_000_000_000) else {
                throw fields.refusal("files", "says no size of \(Takeoff.printed(path)) that is a whole number from 0 to a million million", form)
            }
            return bytes
        }
        var found: [String: NamedFiles.Found] = [:]
        for (path, value) in object {
            switch value {
            case .null: found[path] = .missing
            case .object(let folder):
                var files: [String: Int] = [:]
                for (file, value) in folder { files[file] = try bytes(file, value) }
                found[path] = .folder(files)
            default: found[path] = .file(bytes: try bytes(path, value))
            }
        }
        return NamedFiles(found)
    }
}

/// What a request for an estimate is answered with, as text.
public enum EstimateAnswer: Sendable, Equatable {
    case said(String)
    /// The request does not read, or asks for something that is not there.
    case refused(String)
    /// Nothing can be answered, whatever is asked.
    case failed(String)

    /// The app runs without its store.
    public static let noRecord = failed("QotaFolio's record did not open, so nothing can be estimated.")
    /// The store is open, and did not read.
    public static let unread = failed("QotaFolio's record could not be read, so nothing can be estimated.")
}
