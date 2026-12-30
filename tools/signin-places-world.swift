import Foundation
import Kit
@testable import QotaFolioKit
import Synchronization

// What stands round a sign-in on the bench of tools/signin-places, written by hand: the sheet of paper that the calls go
// on, the flow as each place reaches it, the browser, the provider's servers, its answer to the browser, the Keychain and
// the clock of a sign-in's deadline. Each answers when the scenario says, so that no second of the Mac's decides an order.

/// A window that a person has before him.
enum Place: String, CaseIterable {
    case panel = "the panel", settings = "Settings", sheet = "Settings' sheet"

    var views: String { self == .settings ? "Settings' views" : "\(rawValue)'s views" }
}

/// The calls of one scenario, under what happened before each.
///
/// Under each happening stand first the calls of the controllers and of the parts they work through, in their order. Then
/// come the calls that the views make by themselves once SwiftUI draws them, for one place after the other, each place's in
/// their order. SwiftUI says of no order between two windows, nor between a window it draws and a controller that is told
/// of the same change, and two runs of one build differ there.
@MainActor final class Record {
    private(set) var lines: [String] = []
    private var views: [Place: [String]] = [:]
    /// The place whose views read the flow or the store last, which is the one that speaks next: a view reads the step, or
    /// whether the panel shows, before each word.
    var reading = Place.panel
    /// How many calls there are, so that a rest can tell a new one.
    private(set) var count = 0

    /// Forgets how the scenario was brought to its start.
    func begins() {
        settle()
        lines = []
    }

    /// What happens: a press, a key, a click, an answer of the provider.
    func happens(_ what: String) { lines += ["", "> \(what)"] }

    /// A call of a controller's, of the runtime's or of the sign-in's own, or of a view's that a person pressed.
    func call(_ what: String) {
        lines.append("  \(what)")
        count += 1
    }

    /// A call that a place's views make when SwiftUI draws them.
    func draws(_ what: String, in place: Place) {
        views[place, default: []].append("  \(place.views): \(what)")
        count += 1
    }

    /// Writes down what the views did, once the app is at rest.
    func settle() {
        for place in Place.allCases { lines += views[place] ?? [] }
        views = [:]
    }

    /// What is so. It is no call.
    func stands(_ what: String) { lines.append("  = \(what)") }
}

/// The coordinator as one part of the app reaches it, which writes down who asked it for what. `place` is there for the
/// views of a place.
@MainActor @Observable final class HeardFlow: AddFlowPresenting {
    @ObservationIgnored private let flow: AccountLifecycleCoordinator
    @ObservationIgnored private let who: String
    @ObservationIgnored private let place: Place?
    @ObservationIgnored private let record: Record
    @ObservationIgnored private let name: (AccountID) -> String

    init(_ flow: AccountLifecycleCoordinator, of who: String, _ place: Place?, on record: Record, name: @escaping (AccountID) -> String) {
        (self.flow, self.who, self.place, self.record, self.name) = (flow, who, place, record, name)
    }

    private func asks(_ what: String) {
        if let place { record.reading = place }
        record.call("\(who) asks the flow: \(what)")
    }

    var activeFlow: AccountFlowPhase? {
        if let place { record.reading = place }
        return flow.activeFlow
    }
    var activeFlowProvider: Provider? { flow.activeFlowProvider }
    var pendingConnectedAnnouncement: AccountID? { flow.pendingConnectedAnnouncement }
    var addFlowRefusal: AddFlowRefusal? { flow.addFlowRefusal }

    func consumeConnectedAnnouncement() -> AccountID? {
        let account = flow.consumeConnectedAnnouncement()
        let asked = "consumeConnectedAnnouncement(), which gives \(account.map(name) ?? "nothing")"
        guard let place else { asks(asked); return account }
        record.reading = place
        record.draws("the flow is asked \(asked)", in: place)
        return account
    }

    func beginAddFlow() { asks("beginAddFlow()"); flow.beginAddFlow() }
    func cancelActiveFlow() { asks("cancelActiveFlow()"); flow.cancelActiveFlow() }
    func acknowledgeFailure() { asks("acknowledgeFailure()"); flow.acknowledgeFailure() }
    func retryActiveFlow() { asks("retryActiveFlow()"); flow.retryActiveFlow() }
    func requestNewDeviceCode() { asks("requestNewDeviceCode()"); flow.requestNewDeviceCode() }
    func reopenAuthorizationBrowser() { asks("reopenAuthorizationBrowser()"); flow.reopenAuthorizationBrowser() }

    func submitAdd(name: String, provider: Provider) -> AddFlowRefusal? {
        asks("submitAdd(name: \(name), provider: \(provider.name))")
        return flow.submitAdd(name: name, provider: provider)
    }

    func beginReauth(_ id: AccountID) -> AccountReconnectRefusal? {
        asks("beginReauth(\(name(id)))")
        return flow.beginReauth(id)
    }

    func removeAccount(_ id: AccountID) -> AccountRemovalRefusal? {
        asks("removeAccount(\(name(id)))")
        return flow.removeAccount(id)
    }
}

/// The polling, which on the bench is only told whether the panel shows.
@MainActor @Observable final class ToldStore: AccountsStoring {
    @ObservationIgnored private let record: Record
    @ObservationIgnored private let catalog: any AccountCataloging
    private var visible = false
    /// The panel's views read it, and so does the rule of when an update waits, which speaks no word.
    var isPanelVisible: Bool {
        record.reading = .panel
        return visible
    }
    init(on record: Record, _ catalog: any AccountCataloging) { (self.record, self.catalog) = (record, catalog) }

    func setPanelVisible(_ visible: Bool) {
        record.call("store.setPanelVisible(\(visible))")
        guard visible != self.visible else { return }
        self.visible = visible
    }

    var hasAccount: Bool { !catalog.accounts.isEmpty }
    let manualRefresh: ManualRefreshActivity? = nil
    let readings: AccountReadings = [:]
    let askings: AccountAskings = [:]
    func start() {}
    func stop() {}
    func reconcile(accounts: [Account], reauthenticated: [AccountID: CredentialRevision]) {}
    func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void) {}
    func reportWork(on accounts: Set<AccountID>) {}
    func requestRefreshAll() {}
    func requestRefresh(_ id: AccountID) {}
}

/// Waits, a millisecond at a time, until it holds, or until the one who waits is cancelled.
func waits(until holds: () -> Bool) async throws {
    while !holds() { try await Task.sleep(for: .milliseconds(1)) }
}

/// The browser, which writes down the page, without the parts of its address that are the sign-in's own.
struct HeardBrowser: BrowserOpening {
    let record: Record

    func open(_ url: URL) async -> Bool {
        await record.call("browser.open(\(url.host() ?? "?")\(url.path()))")
        return true
    }
}

/// The clock of the deadlines, which stands until the scenario moves it.
final class MovedClock: MonotonicClock {
    private let instant = Mutex(ContinuousClock.now)
    var now: ContinuousClock.Instant { instant.withLock { $0 } }
    func advance(by duration: Duration) { instant.withLock { $0 += duration } }
    func sleep(until deadline: ContinuousClock.Instant) async throws { try await waits { now >= deadline } }
}

/// The page that Anthropic's page goes back to, which is ready, and hears an answer, when the scenario says. The real one
/// opens a port.
final class ReturnPage: AnthropicCallbackListening {
    private let ready = Mutex(false)
    private let answer = Mutex<AnthropicCallbackOutcome?>(nil)
    func isReady() { ready.withLock { $0 = true } }
    func hears(_ outcome: AnthropicCallbackOutcome) { answer.withLock { $0 = outcome } }

    func startIPv4Only(expectedState: SecretString) async throws -> AnthropicListenerReady {
        try await waits { ready.withLock { $0 } }
        return AnthropicListenerReady(port: 1, redirectURI: URL(string: "http://localhost:1/callback")!)
    }

    func awaitCallback() async throws -> AnthropicCallbackOutcome {
        try await waits { answer.withLock { $0 != nil } }
        return answer.withLock { $0! }
    }

    func stop() async {}
}

/// The providers' servers, whose answers are written here. The code and the exchange of a grant wait until the scenario
/// lets them go, as on a slow network, so the steps that start and finish are there to be seen.
final class Servers: HTTPTransport {
    private struct State {
        var codesAreHeld = true
        var approved = false
        var exchangeIsHeld = true
        var startRefusal: (status: Int, retryAfter: String?)?
        var asked = 0
    }
    private let state = Mutex(State())
    private let expires: String

    init(codeExpires: Date) { expires = codeExpires.ISO8601Format() }

    /// The person typed the code on the provider's page, and approved.
    func approve() { state.withLock { $0.approved = true } }
    /// Holds each answer again, for a second sign-in of one scenario.
    func holdAgain() { state.withLock { ($0.codesAreHeld, $0.approved, $0.exchangeIsHeld) = (true, false, true) } }
    func letCodesGo() { state.withLock { $0.codesAreHeld = false } }
    func letExchangeGo() { state.withLock { $0.exchangeIsHeld = false } }
    /// Asks for a code are answered with this status from now on.
    func refuseCodes(_ status: Int?, retryAfter: String? = nil) {
        state.withLock { $0.startRefusal = status.map { ($0, retryAfter) } }
    }

    func send(_ request: URLRequest, maxResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        func answer(_ status: Int, _ body: String = "{}", _ headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        switch url.path() {
        case "/api/accounts/deviceauth/usercode":
            try await waits { state.withLock { !$0.codesAreHeld } }
            if let refusal = state.withLock({ $0.startRefusal }) {
                return answer(refusal.status, "{}", refusal.retryAfter.map { ["Retry-After": $0] } ?? [:])
            }
            let nth = state.withLock { state in state.asked += 1; return state.asked }
            let code = nth == 1 ? "ABCD-EFGH" : "JKLM-NPQR"
            return answer(200, #"{"device_auth_id":"device-\#(nth)","user_code":"\#(code)","interval":"5","expires_at":"\#(expires)"}"#)
        case "/api/accounts/deviceauth/token":
            return state.withLock { $0.approved }
                ? answer(200, #"{"authorization_code":"code","code_challenge":"challenge","code_verifier":"verifier"}"#) : answer(403)
        case "/oauth/token", "/v1/oauth/token":
            try await waits { state.withLock { !$0.exchangeIsHeld } }
            let claims = Base64URL.encode(Data(#"{"https://api.openai.com/auth":{"chatgpt_account_id":"acct-new"}}"#.utf8))
            return answer(200, #"{"access_token":"access","refresh_token":"refresh","expires_in":28800,"scope":"user:profile","id_token":"e30.\#(claims).x"}"#)
        default:
            return answer(404)
        }
    }
}

/// Whose account a grant is, as the scenario says.
final class NamedIdentity: ProviderIdentityFetching {
    let provider: Provider = .anthropic
    private let account = Mutex("acct-new")
    func says(_ key: String) { account.withLock { $0 = key } }
    func fetchIdentity(token: ValidAccessToken) async throws -> Account.ProviderIdentity {
        Account.ProviderIdentity(accountKey: account.withLock { $0 }, organizationKey: nil)
    }
}

/// The Keychain, slow to answer when the scenario says, so that the step that saves is there to be seen. It blocks the
/// vault's own thread, as a slow Keychain does.
final class SlowKeychain: CredentialItemStore {
    private let items = InMemoryItemStore()
    private let gate = Mutex<DispatchSemaphore?>(nil)

    func hold() { gate.withLock { $0 = DispatchSemaphore(value: 0) } }
    func letGo() { gate.withLock { gate in gate?.signal(); gate = nil } }

    func upsert(_ data: Data, for reference: CredentialReference) throws {
        gate.withLock { $0 }?.wait()
        try items.upsert(data, for: reference)
    }
    func read(_ reference: CredentialReference) throws -> Data? { try items.read(reference) }
    func delete(_ reference: CredentialReference) throws { try items.delete(reference) }
    func deleteAllOwnedItems() throws { try items.deleteAllOwnedItems() }
    func enumerateReferences() throws -> Set<CredentialReference> { try items.enumerateReferences() }
}

/// Random bytes that are the same at each run, and never the same twice in one.
final class CountedBytes: RandomBytesGenerating {
    private let asked = Mutex(UInt8(0))
    func bytes(_ count: Int) -> Data { Data(repeating: asked.withLock { $0 &+= 1; return $0 }, count: count) }
}

struct Unheard: RedactingLog {
    func emit(_ event: DiagEvent) {}
}
