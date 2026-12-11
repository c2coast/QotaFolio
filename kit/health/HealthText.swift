import Foundation

extension HealthLine {
    /// The text of the Health list, written once. `qota doctor` prints it, so a person who reads only the terminal
    /// knows what is true and what to do. Each line is its state, its title, and what is true, and a line that has a
    /// step is followed by the step: where its button is, then its words. The summary, last, counts what waits for the
    /// person and what stopped. A part that is off is not counted: nothing waits for him.
    ///
    ///     ok         Account Work: Work is signed in.
    ///     needs you  Claude Code: Claude Code is not connected to QotaFolio.
    ///                Step: Press Connect Claude Code in QotaFolio's Settings.
    ///
    ///     1 step waits for you.
    public static func text(of lines: [HealthLine]) -> String {
        let width = State.allCases.map { $0.word.count }.max() ?? 0
        var out: [String] = []
        for line in lines {
            let label = line.subject.map { "\(line.title) \($0.name)" } ?? line.title
            out.append("\(line.state.word.padding(toLength: width, withPad: " ", startingAt: 0))  \(label): \(line.says)")
            if let step = line.step {
                let said = [step.action?.instruction(subject: line.subject), step.words].compactMap { $0 }.joined(separator: " ")
                out.append("\(String(repeating: " ", count: width))  Step: \(said)")
            }
        }
        if !out.isEmpty { out.append("") }
        out.append(summary(of: lines))
        return out.joined(separator: "\n") + "\n"
    }

    /// The summary: "Nothing waits for you.", or what waits and what stopped, as sentences. Settings shows it over the
    /// list, and the text ends with it.
    public static func summary(of lines: [HealthLine]) -> String {
        let waiting = lines.filter { $0.state == .needsYou }.count
        let broken = lines.filter { $0.state == .broken }.count
        var said: [String] = []
        if waiting > 0 { said.append(waiting == 1 ? "1 step waits for you." : "\(waiting) steps wait for you.") }
        if broken > 0 { said.append(broken == 1 ? "1 part stopped working." : "\(broken) parts stopped working.") }
        return said.isEmpty ? "Nothing waits for you." : said.joined(separator: " ")
    }
}

extension HealthLine.State: CaseIterable {
    public static let allCases: [HealthLine.State] = [.ok, .needsYou, .broken, .off]

    /// The word a text prints for the state, and a view says aloud.
    public var word: String {
        switch self {
        case .ok: "ok"
        case .needsYou: "needs you"
        case .broken: "broken"
        case .off: "off"
        }
    }
}
