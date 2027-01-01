import Foundation

/// One entry of a post's `work`: a turn as the mod says it, its totals so far and all that names it. `run` holds the ids,
/// the kind, the times and the brief's length as they came, and `Room.runs` puts them right.
public nonisolated struct TurnSaid: Decodable, Sendable, Equatable {
    var run: Run

    private enum Key: String, CodingKey {
        case turn, agent, conversation, parent, kind, type, workflow, background, opened, whole, model, effort, startedAt, endedAt, outcome
        case requests, first, last, input, written5m, written1h, read, output, steps, firstRead, lastOutput
        case answerChars, parentAtStart, parentAtEnd, briefChars
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let sum = { (key: Key) in try c.count(key, most: 1_000_000_000_000) }
        run = Run(
            turn: try c.id(.turn), agent: try c.id(.agent), conversation: try c.id(.conversation), parent: try c.idIfPresent(.parent),
            kind: try c.decode(Run.Kind.self, forKey: .kind), type: try c.decodeIfPresent(String.self, forKey: .type),
            workflow: try c.idIfPresent(.workflow), background: try c.decodeIfPresent(Bool.self, forKey: .background),
            opened: try c.decodeIfPresent(Run.Opened.self, forKey: .opened), whole: try c.decode(Bool.self, forKey: .whole),
            model: try c.id(.model), effort: try c.idIfPresent(.effort),
            startedAt: Seat.date(try c.time(.startedAt)), endedAt: Seat.date(try c.time(.endedAt)),
            outcome: try c.decodeIfPresent(Run.Outcome.self, forKey: .outcome),
            requests: try c.count(.requests), first: try c.count(.first), last: try c.count(.last),
            tokens: Run.Tokens(input: try sum(.input), written5m: try sum(.written5m), written1h: try sum(.written1h),
                               read: try sum(.read), output: try sum(.output)),
            steps: try c.countIfPresent(.steps), firstRead: try c.countIfPresent(.firstRead), lastOutput: try c.countIfPresent(.lastOutput),
            answerChars: try c.countIfPresent(.answerChars), parentAtStart: try c.countIfPresent(.parentAtStart),
            parentAtEnd: try c.countIfPresent(.parentAtEnd), briefChars: try c.countIfPresent(.briefChars))
    }

    /// A post's `work`: the entries that read, and those that did not, each in order.
    struct List: Decodable {
        var turns: [TurnSaid] = []
        var refused: [SessionPost.Refused] = []

        init(from decoder: any Decoder) throws {
            for entry in try decoder.singleValueContainer().decode([Entry].self) {
                switch entry {
                case .said(let turn): turns.append(turn)
                case .refused(let entry): refused.append(entry)
                }
            }
        }

        /// One element of the list, which always decodes: as the turn it says, or as why it does not read.
        private enum Entry: Decodable {
            case said(TurnSaid)
            case refused(SessionPost.Refused)

            init(from decoder: any Decoder) {
                do {
                    self = .said(try TurnSaid(from: decoder))
                } catch {
                    let agent = try? decoder.container(keyedBy: Key.self).id(.agent)
                    self = .refused(SessionPost.Refused(id: agent, why: SessionPost.reason(error)))
                }
            }
        }
    }
}

/// What a post says in `work`, as the runs that the record keeps.
///
/// - **The ids.** `main` is the session's main loop, and its conversation's id stands for it, as `agent` and as `parent`.
/// - **A teammate in a pane of its own** is a process of its own, so its work is that process's main loop. Its turns are of
///   kind `pane`, and its type and its parent are those of its lead's row for it, once the lead has posted. When the lead's
///   main loop launched it, its parent is the conversation that first named it, also after the lead's `/clear`.
/// - **The brief's length** is kept for an agent's launch alone. What a person typed and what a lead wrote to an agent later
///   leave none, whatever the entry says.
/// - **The times.** One later than the post is the post's, and a start is never after its end.
/// - **The model.** Only one whose name begins with `claude-` is kept. A local model is no plan's work, and a name that a
///   company's own cloud gives can hold its account's number.
extension Room {
    /// The runs of a post, which can be from an older copy of the mod than the seat's. It changes nothing in the Room.
    func runs(of post: SessionPost, at now: Int64) -> [Run] {
        guard let work = post.work else { return [] }
        let lead = root(of: Seat(session: post.session, lastPost: now))
        let pane = post.session.teammate
        return work.filter { $0.run.model.hasPrefix("claude-") }.map { said in
            var run = said.run
            let isMain = run.agent == "main"
            if run.parent == "main" { run.parent = run.conversation }
            if isMain {
                (run.agent, run.parent) = (run.conversation, nil)
                if let pane {
                    let row = lead.agents[pane]
                    run.kind = .pane
                    run.type = row?.type ?? run.type
                    run.parent = row.flatMap { ($0.parent ?? "main") == "main" ? lead.launchedPanes[pane] : $0.parent }
                }
            }
            if run.opened != .launch || (isMain && pane == nil) { run.briefChars = nil }
            run.endedAt = min(run.endedAt, Seat.date(now))
            run.startedAt = min(run.startedAt, run.endedAt)
            return run
        }
    }
}
