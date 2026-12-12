import Foundation
import Health
import Kit
import Panes
import QotaFolioCore

/// The app's side of the Health list: it reads each fact where the app keeps it, and hands the pure lines the facts.
/// The hub carries the text it makes to `qota doctor`, and the app's views show its lines. Everything it reads is the main actor's, and a read of a
/// permission is the app's own, which is why the app writes the text and a `qota` in a terminal does not.
@MainActor
public struct HealthHost {
    let version: String
    let accounts: @MainActor () -> [AccountConfig]
    let newestReadings: @MainActor () -> [Reading]
    /// The words of the provider's refusal that ended an account's sign-in, when the app kept them.
    let refusal: @MainActor (QotaFolioModel.AccountID) -> String?
    let deckIsOn: @MainActor () -> Bool
    /// The connection and why the last press of Connect failed, or nil for a build that connects nothing.
    let claudeCode: @MainActor () -> (connection: Connection, failure: String?)?
    /// Whether QotaFolio updates itself, or nil for a build that has no updater.
    let updating: @MainActor () -> Updating?
    /// The login item, or nil for an identity that has none.
    let login: @MainActor () -> LoginFact?
    let panesAreAllowed: @MainActor () -> Bool
    let panesMayAsk: Bool
    let paneNames: [String]

    public init(
        version: String,
        accounts: @escaping @MainActor () -> [AccountConfig],
        newestReadings: @escaping @MainActor () -> [Reading],
        refusal: @escaping @MainActor (QotaFolioModel.AccountID) -> String?,
        deckIsOn: @escaping @MainActor () -> Bool,
        claudeCode: @escaping @MainActor () -> (connection: Connection, failure: String?)?,
        updating: @escaping @MainActor () -> Updating? = { nil },
        login: @escaping @MainActor () -> LoginFact?,
        panesAreAllowed: @escaping @MainActor () -> Bool = { PaneAccess.isAllowed },
        panesMayAsk: Bool = PaneAccess.mayAsk,
        paneNames: [String] = AccessSettings.current.paneNames
    ) {
        (self.version, self.accounts, self.newestReadings, self.refusal) = (version, accounts, newestReadings, refusal)
        (self.deckIsOn, self.claudeCode, self.updating, self.login, self.panesAreAllowed, self.paneNames)
            = (deckIsOn, claudeCode, updating, login, panesAreAllowed, paneNames)
        self.panesMayAsk = panesMayAsk
    }

    /// What the list reads now, given the week of each session in the Room.
    public func facts(weeks: [SessionWeek]) -> HealthFacts {
        let configs = accounts()
        let kept = configs.map { Kit.Account($0) }
        let said = zip(configs, kept).map { config, account in
            let signedIn = account.status == .connected
            return AccountFact(id: account.id, name: account.name, provider: account.provider.name, signedIn: signedIn, reason: signedIn ? nil : refusal(config.id))
        }
        let link = claudeCode()
        return HealthFacts(
            accounts: said, connection: link?.connection, connectFailure: link?.failure, deckIsOn: deckIsOn(),
            panesAreAllowed: panesAreAllowed(), panesMayAsk: panesMayAsk, paneNames: paneNames,
            updating: updating(), login: login(), sessions: SessionsFact(weeks: weeks, accounts: kept, newest: newestReadings())
        )
    }

    /// The lines Settings and the panel's first steps show, given the week of each session in the Room.
    public func lines(weeks: [SessionWeek]) -> [HealthLine] {
        Health.lines(facts(weeks: weeks))
    }

    /// The text `qota doctor` prints, given the week of each session in the Room.
    public func text(weeks: [SessionWeek]) -> String {
        Health.text(facts(weeks: weeks), version: version)
    }
}
