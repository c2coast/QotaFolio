import Foundation
import Health
import Kit
import Observation

/// What each step's button does: one function for each action, which the app wires to the part it acts on.
/// `signIn` is handed the id of the account whose line it is, because two accounts may share a name.
public struct HealthActions {
    public var addAccount: @MainActor () -> Void
    public var signIn: @MainActor (_ account: AccountID) -> Void
    public var connectClaudeCode: @MainActor () -> Void
    public var turnDeckOn: @MainActor () -> Void
    public var allowPanes: @MainActor () -> Void
    public var updateAutomatically: @MainActor () -> Void
    public var openAtLogin: @MainActor () -> Void
    public var openLoginItemsSettings: @MainActor () -> Void

    public init(
        addAccount: @escaping @MainActor () -> Void,
        signIn: @escaping @MainActor (_ account: AccountID) -> Void,
        connectClaudeCode: @escaping @MainActor () -> Void,
        turnDeckOn: @escaping @MainActor () -> Void,
        allowPanes: @escaping @MainActor () -> Void,
        updateAutomatically: @escaping @MainActor () -> Void = {},
        openAtLogin: @escaping @MainActor () -> Void,
        openLoginItemsSettings: @escaping @MainActor () -> Void
    ) {
        (self.addAccount, self.signIn, self.connectClaudeCode, self.turnDeckOn)
            = (addAccount, signIn, connectClaudeCode, turnDeckOn)
        (self.allowPanes, self.updateAutomatically) = (allowPanes, updateAutomatically)
        (self.openAtLogin, self.openLoginItemsSettings) = (openAtLogin, openLoginItemsSettings)
    }

    @MainActor func perform(_ action: HealthLine.Step.Action, subject: HealthLine.Subject?) {
        switch action {
        case .addAccount: addAccount()
        case .signIn: if let subject { signIn(subject.account) }
        case .connectClaudeCode: connectClaudeCode()
        case .turnDeckOn: turnDeckOn()
        case .allowPanes: allowPanes()
        case .updateAutomatically: updateAutomatically()
        case .openAtLogin: openAtLogin()
        case .openLoginItemsSettings: openLoginItemsSettings()
        }
    }
}

/// The Health list as the app's views read it: the lines as they are now, what each step's button does, and whether
/// the panel's first steps are over. Settings shows every line, and the panel shows the first steps. A view on screen
/// watches it, which reads the lines again once a second, and a press reads them again at once, so a step that is
/// done leaves without a wait.
///
/// The first steps are for a Mac being set up. They are over when the person closes them, or at the first read in
/// which no first step is left, and they do not come back: the preferences keep that. Settings always has the whole list.
@MainActor @Observable
public final class HealthBoard {
    public static let firstStepsOverKey = "panel.firstSteps.over.v1"

    /// The lines as last read: nil before the first read.
    public private(set) var lines: [HealthLine]?
    public private(set) var firstStepsAreOver: Bool

    @ObservationIgnored private var read: @MainActor () async -> [HealthLine]
    @ObservationIgnored private var actions: HealthActions
    @ObservationIgnored private let defaults: UserDefaults

    /// `read` gives the lines now. The app hands the reading of the Room and the connection later, in `attach`.
    public init(defaults: UserDefaults, actions: HealthActions, read: @escaping @MainActor () async -> [HealthLine] = { [] }) {
        (self.defaults, self.actions, self.read) = (defaults, actions, read)
        firstStepsAreOver = defaults.bool(forKey: Self.firstStepsOverKey)
    }

    /// The reading of the lines and the action that connects Claude Code, which the app makes after the views.
    public func attach(read: @escaping @MainActor () async -> [HealthLine], connectClaudeCode: @escaping @MainActor () -> Void) {
        self.read = read
        actions.connectClaudeCode = connectClaudeCode
    }

    /// The steps the panel shows: none before the first read, and none once they are over.
    public var firstSteps: [HealthLine] {
        guard !firstStepsAreOver, let lines else { return [] }
        return Health.firstSteps(lines)
    }

    /// Reads the lines again. A read in which no first step is left ends the first steps.
    public func refresh() async {
        let now = await read()
        if now != lines { lines = now }
        if Health.firstSteps(now).isEmpty { closeFirstSteps() }
    }

    /// Reads the lines now and once a second, until the task that calls it is cancelled.
    public func watch() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Takes the line's step: does its action, then reads the lines again.
    public func press(_ line: HealthLine) async {
        guard let action = line.step?.action else { return }
        actions.perform(action, subject: line.subject)
        await refresh()
    }

    /// Closes the first steps for good.
    public func closeFirstSteps() {
        guard !firstStepsAreOver else { return }
        firstStepsAreOver = true
        defaults.set(true, forKey: Self.firstStepsOverKey)
    }
}
