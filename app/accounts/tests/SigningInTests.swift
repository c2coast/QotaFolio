import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// Signing in as it goes when nothing cuts it short: the steps on screen, the row and the one announcement at the end, and
/// which second sign-in the list takes. Each case is worked out by hand from the rule it names. What a sign-in leaves when it
/// is cut short is `CutShortSignInTests`.
@MainActor
@Suite("Signing in")
struct SigningInTests {
    static let (work, home) = (SignInBench.work, SignInBench.home)
    nonisolated static let (workIdentity, otherIdentity) = (ReconnectRuleTests.work, ReconnectRuleTests.other)
    static let (workSignIn, homeSignIn) = (CutShortSignInTests.workSignIn, CutShortSignInTests.homeSignIn)

    /// The app with the one account Work, connected, and what its row knows of whose account it is.
    static func holdingWork(as identity: Account.ProviderIdentity? = workIdentity) async throws -> SignInBench {
        var work = CutShortSignInTests.account(work, .connected, workIdentity)
        work.identity = identity
        return try await SignInBench(holding: [work], signIns: [workSignIn])
    }

    // MARK: - The steps on screen

    @Test("Each step that a sign-in reports is on screen before its report returns, in the order it was reported")
    func eachStepIsShownAtOnce() async throws {
        let page = AccountFlowPhase.waitingInBrowser(authorizationURL: URL(string: "https://claude.ai/oauth/authorize")!)
        let (bench, shown) = (try await SignInBench(), Phases())
        bench.add("Work", .granting("new", phases: [page, .exchanging]) { [coordinator = bench.coordinator] in
            if let step = coordinator.activeFlow { shown.heard.append(step) }
        })
        try await bench.asked()
        #expect(shown.heard == [page, .exchanging])
        await bench.quit()
    }

    /// The cancelled attempt still runs, and reports once more. He is by then typing the name of another account.
    @Test("A step reported after Escape does not take the place of what is on screen now")
    func aStepAfterEscape() async throws {
        let (bench, reports) = (try await SignInBench(), Phases())
        let signIn = ScriptedSignIn.granting("new", waits: true, late: [.exchanging]) { reports.heard.append(.exchanging) }
        bench.add("Work", signIn)
        try await bench.until("the sign-in was finishing") { bench.coordinator.activeFlow == .exchanging }
        bench.escape()
        #expect(bench.coordinator.activeFlow == nil)
        bench.coordinator.beginAddFlow()
        signIn.letGo()
        try await bench.until("the late step was reported") { reports.heard.count == 2 }
        #expect(bench.coordinator.activeFlow == .naming)
        await bench.settled()
        #expect(bench.coordinator.activeFlow == .naming && bench.catalog.accounts == [])
        await bench.quit()
    }

    /// The same press adds an account or signs one in again when no failure is on screen.
    @Test("A failed sign-in stays on screen until he dismisses it, and nothing else begins over it")
    func aFailureStays() async throws {
        let bench = try await Self.holdingWork()
        bench.add("Personal", .failing(.denied))
        try await bench.until("the sign-in failed") { bench.coordinator.activeFlow == .failed(.signIn(.denied)) }
        await bench.settled()
        bench.coordinator.beginAddFlow()
        #expect(bench.coordinator.beginReauth(Self.work) == .anotherAccountFlowIsOpen)
        #expect(bench.coordinator.activeFlow == .failed(.signIn(.denied)))

        bench.coordinator.acknowledgeFailure()
        #expect(bench.coordinator.activeFlow == nil)
        bench.coordinator.beginAddFlow()
        #expect(bench.coordinator.activeFlow == .naming)
        await bench.quit()
    }

    // MARK: - The end of an add

    @Test("An add that ends leaves a connected account in the list, no step on screen, and one announcement")
    func anAddThatEnds() async throws {
        let bench = try await SignInBench()
        bench.add("Work", .granting("new"))
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        let account = try #require(bench.catalog.accounts.only, "the list holds one account")
        #expect(account.name == "Work" && account.status == .connected && account.identity == Self.workIdentity)
        #expect(bench.coordinator.consumeConnectedAnnouncement() == account.id)
        #expect(bench.coordinator.consumeConnectedAnnouncement() == nil)
        await bench.quit()
    }

    // MARK: - A second sign-in to an account already here

    @Test("A second sign-in to an account already here is refused by its name, and leaves nothing")
    func aSecondSignIn() async throws {
        let bench = try await Self.holdingWork()
        bench.add("Personal", .granting("again"))
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add was refused") { bench.coordinator.activeFlow == .failed(.alreadyConnected(accountName: "Work")) }
        await bench.settled()
        #expect(bench.catalog.accounts.map(\.name) == ["Work"] && bench.catalog.pendingReservationCount == 0)
        #expect(bench.kept == bench.named)
        #expect(try bench.saved(Self.work) == "claude-access-1")
        #expect(bench.coordinator.pendingConnectedAnnouncement == nil)
        #expect(await bench.ended() == [])
        await bench.quit()
    }

    /// One person can hold several organizations at a provider, each with limits of its own.
    @Test("A second organization of an account already here is an account of its own")
    func aSecondOrganization() async throws {
        let consulting = Account.ProviderIdentity(accountKey: "acct-work", organizationKey: "org-consulting")
        let bench = try await Self.holdingWork()
        bench.add("Consulting", .granting("consulting"))
        try await bench.asked()
        bench.provider.answer(consulting)
        try await bench.until("the add ended") { bench.coordinator.activeFlow != .storing && bench.coordinator.activeFlow != .exchanging }
        #expect(bench.coordinator.activeFlow == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Consulting"])
        #expect(bench.catalog.accounts.map(\.identity) == [Self.workIdentity, consulting])
        #expect(bench.kept == bench.named)
        await bench.quit()
    }

    /// Claude's profile as Anthropic answers it, through the parser the app reads it with.
    @Test("The email address in a provider's answer is nowhere in the store")
    func theAddressIsNotKept() async throws {
        let bench = try await SignInBench()
        bench.add("Work", .granting("new"))
        try await bench.asked()
        bench.provider.answer(try AnthropicProfileParser.parse(Data(
            #"{"account":{"uuid":"acct-new","email_address":"person@example.com"},"email":"person@example.com"}"#.utf8)))
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        await bench.settled()
        #expect(bench.catalog.accounts.map(\.identity) == [Account.ProviderIdentity(accountKey: "acct-new", organizationKey: nil)])
        let files = try FileManager.default.contentsOfDirectory(at: bench.mac.folder, includingPropertiesForKeys: nil).map { try Data(contentsOf: $0) }
        #expect(files.contains { $0.range(of: Data("acct-new".utf8)) != nil })
        #expect(!files.contains { $0.range(of: Data("person@example.com".utf8)) != nil })
        await bench.quit()
    }

    /// The row's own question goes out when the add begins, and has no answer here.
    @Test("An account whose provider never said whose it is does not keep another out")
    func aRowWithNoIdentity() async throws {
        let bench = try await Self.holdingWork(as: nil)
        bench.add("Personal", .granting("new"))
        bench.provider.answer(Self.workIdentity, question: try await bench.asked(about: "access-new"))
        try await bench.until("the add ended") { bench.coordinator.activeFlow != .storing && bench.coordinator.activeFlow != .exchanging }
        #expect(bench.coordinator.activeFlow == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Personal"])
        #expect(bench.catalog.accounts.map(\.identity) == [nil, Self.workIdentity])
        await bench.quit()
    }

    // MARK: - The end of a reconnect

    /// The answer the provider gave, or none within the wait.
    @Test("A reconnect of the same account takes the new sign-in, and one whose provider cannot say puts the account in doubt",
          arguments: [workIdentity, nil])
    func aReconnectThatEnds(answer: Account.ProviderIdentity?) async throws {
        let bench = try await SignInBench(
            holding: [CutShortSignInTests.account(Self.work, .needsSignIn(failedRevision: nil), Self.workIdentity)], signIns: [Self.workSignIn],
            readings: ReconnectTests.held)
        bench.reconnect(Self.work, .granting("new"))
        try await bench.asked()
        bench.provider.answer(answer)
        try await bench.until("the reconnect ended") { bench.coordinator.activeFlow == nil }
        #expect(bench.coordinator.consumeConnectedAnnouncement() == Self.work)
        #expect(try bench.saved(Self.work) == "access-new")
        await bench.quit()
        let left = try await bench.onDisk()
        let account = try #require(left.accounts.only, "the store holds one account")
        #expect(account.status == .connected && account.identity == Self.workIdentity && account.identityInDoubt == (answer == nil))
        #expect(left.readings == ReconnectTests.held)
    }

    @Test("A reconnect that gives another account of the list says which, and the account keeps the sign-in it had")
    func aReconnectToAnotherOfTheList() async throws {
        let bench = try await SignInBench(
            holding: [CutShortSignInTests.account(Self.work, .connected, Self.workIdentity),
                      CutShortSignInTests.account(Self.home, .connected, Self.otherIdentity, order: 1)],
            signIns: [Self.workSignIn, Self.homeSignIn])
        let before = bench.catalog.accounts
        bench.reconnect(Self.work, .granting("home-again"))
        try await bench.asked()
        bench.provider.answer(Self.otherIdentity)
        try await bench.until("the reconnect was refused") { bench.coordinator.activeFlow == .failed(.anotherAccount(accountName: "Work", other: .listed(name: "Home"))) }
        await bench.settled()
        #expect(bench.catalog.accounts == before)
        #expect(try bench.saved(Self.work) == "claude-access-1" && bench.saved(Self.home) == "access-home")
        #expect(await bench.ended() == [])
        await bench.quit()
    }

    /// He signs in again to Work, and the browser gives an account that is not in QotaFolio. Work works, asks for a sign-in,
    /// or is in doubt. The other account's grant is ended, but for the last: the sign-in that Work has may be the other
    /// account's. Then he takes the step's offer, and signs in to the other account for itself.
    @Test("A reconnect that gives an account not in the list leaves the account as it was, says so, and offers to add the other",
          arguments: [(Account.Status.connected, false), (.needsSignIn(failedRevision: Polls.revision.rawValue.uuidString), false), (.connected, true)])
    func aReconnectToAnAccountNotInTheList(status: Account.Status, inDoubt: Bool) async throws {
        let work = CutShortSignInTests.account(Self.work, status, Self.workIdentity, inDoubt: inDoubt)
        let bench = try await SignInBench(holding: [work], signIns: [Self.workSignIn], readings: ReconnectTests.held)
        bench.reconnect(Self.work, .granting("other"))
        let question = try await bench.asked(about: "access-other")
        bench.provider.answer(Self.otherIdentity, question: question)
        try await bench.until("the reconnect was refused") { bench.coordinator.activeFlow == .failed(.anotherAccount(accountName: "Work", other: .new)) }
        await bench.settled()
        #expect(bench.catalog.accounts == [work])
        #expect(try bench.saved(Self.work) == "claude-access-1" && bench.kept == bench.named)
        #expect(bench.coordinator.pendingConnectedAnnouncement == nil)
        #expect(await bench.ended() == (inDoubt ? [] : ["refresh-other"]))

        bench.coordinator.acknowledgeFailure()
        bench.add("Personal", .granting("other-again"))
        bench.provider.answer(Self.otherIdentity, question: try await bench.asked(about: "access-other-again"))
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        await bench.quit()
        let left = try await bench.onDisk()
        #expect(left.accounts.first == work)
        #expect(left.accounts.map(\.name) == ["Work", "Personal"] && left.accounts.last?.identity == Self.otherIdentity)
        #expect(left.readings == ReconnectTests.held)
    }

    /// Work and nineteen ChatGPT accounts are the twenty that the list holds, so the other account has no place in it.
    @Test("A reconnect that gives an account not in a full list leaves the list as it was, and offers no add")
    func aReconnectInAFullList() async throws {
        let others = (1...19).map { number in
            Account(id: AccountID("00000000-0000-4000-8000-0000000001\(number + 10)"), provider: .openai, name: "ChatGPT \(number)", order: number,
                    status: .needsSignIn(failedRevision: nil), identity: .init(accountKey: "acct-\(number)", organizationKey: nil))
        }
        let bench = try await SignInBench(holding: [CutShortSignInTests.account(Self.work, .connected, Self.workIdentity)] + others,
                                          signIns: [Self.workSignIn])
        let before = bench.catalog.accounts
        #expect(before.count == 20)
        bench.reconnect(Self.work, .granting("other"))
        bench.provider.answer(Self.otherIdentity, question: try await bench.asked(about: "access-other"))
        try await bench.until("the reconnect was refused") {
            bench.coordinator.activeFlow == .failed(.anotherAccount(accountName: "Work", other: .newInAFullList))
        }
        await bench.settled()
        #expect(bench.catalog.accounts == before)
        #expect(try bench.saved(Self.work) == "claude-access-1")
        #expect(await bench.ended() == ["refresh-other"])
        await bench.quit()
    }

    /// Home's provider never said whose Home is, so the grant that the reconnect of Work brought may be Home's. Or the grant
    /// is Work's own at the provider, in another organization.
    @Test("A reconnect refused as another account's asks the provider to end nothing when the grant may be an account's of the list",
          arguments: [(otherIdentity, true), (ReconnectRuleTests.workElsewhere, false)])
    func aRefusedReconnectThatMayBeListed(answer: Account.ProviderIdentity, isBesideAnUnknown: Bool) async throws {
        var home = CutShortSignInTests.account(Self.home, .connected, Self.otherIdentity, order: 1)
        home.identity = nil
        let bench = try await SignInBench(
            holding: [CutShortSignInTests.account(Self.work, .connected, Self.workIdentity)] + (isBesideAnUnknown ? [home] : []),
            signIns: [Self.workSignIn] + (isBesideAnUnknown ? [Self.homeSignIn] : []))
        let before = bench.catalog.accounts
        bench.reconnect(Self.work, .granting("other"))
        bench.provider.answer(answer, question: try await bench.asked(about: "access-other"))
        try await bench.until("the reconnect was refused") { bench.coordinator.activeFlow == .failed(.anotherAccount(accountName: "Work", other: .new)) }
        await bench.settled()
        #expect(bench.catalog.accounts == before && bench.kept == bench.named)
        #expect(await bench.ended() == [])
        await bench.quit()
    }
}
