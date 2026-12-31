@testable import QotaFolioKit
import Testing

/// What is said of an arrival and of an account that is connected, and when it is not said, as version 1.26.0 did it, but for a
/// failure, which waits for the keyboard since 1.30.0. Those expected values are worked out by hand from where the person is.
/// See `SignInPlaceTests` for where the others are from. The sentences of the steps are `ArrivalWordsTests`'.
@Suite("What a sign-in says once")
struct SpokenTests {
    private var spoken = SpokenArrival()

    private func words(_ step: AccountFlowPhase) -> String? {
        switch step {
        case .naming: "the form"
        case .starting: "the start"
        case .waitingInBrowser: "the browser"
        case .awaitingDeviceCode(let code, _, _): "the code \(code)"
        case .exchanging, .storing: nil
        case .failed: "the refusal"
        }
    }

    private mutating func said(_ step: AccountFlowPhase?, onScreen: Bool = true, hasKeyboard: Bool = true) -> String? {
        spoken.sentence(at: step, onScreen: onScreen, hasKeyboard: hasKeyboard, words: words)
    }

    @Test("Each step is said as it arrives, and one with no words says nothing")
    mutating func arrivals() {
        #expect(said(nil) == nil)
        #expect(said(.naming) == "the form")
        #expect(said(.starting) == "the start")
        #expect(said(Steps.browser) == "the browser")
        #expect(said(.exchanging) == nil && said(.storing) == nil)
        #expect(said(Steps.refused) == "the refusal")
        #expect(said(.starting) == "the start")
    }

    @Test("A code that comes again with a later deadline is not said again")
    mutating func sameSentence() {
        #expect(said(Steps.code(expiring: 900)) == "the code ABCD-EFGH")
        #expect(said(Steps.code(expiring: 905)) == nil)
    }

    @Test("A step that arrives with the panel away is said when it opens, and one he has heard is not said again (`panel-away-by-the-batteries-refusal`)")
    mutating func away() {
        #expect(said(Steps.browser) == "the browser")
        #expect(said(Steps.browser, onScreen: false) == nil)
        #expect(said(Steps.browser) == nil)
        #expect(said(Steps.refused, onScreen: false) == nil)
        #expect(said(Steps.refused) == "the refusal")
    }

    @Test("A sign-in that ran out of time behind his work is said when he comes back to it, once, and not into the app he is in (`panel-out-of-time-and-he-comes-back`)")
    mutating func behindHisWork() {
        #expect(said(Steps.browser) == "the browser")
        #expect(said(Steps.outOfTime, hasKeyboard: false) == nil)
        #expect(said(Steps.outOfTime) == "the refusal")
        #expect(said(Steps.outOfTime, hasKeyboard: false) == nil)
        #expect(said(Steps.outOfTime) == nil)
    }

    @Test("A sign-in that ran out of time with the panel away is said when the panel opens (`panel-away-by-the-batteries-out-of-time-and-opened-after`)")
    mutating func awayOutOfTime() {
        #expect(said(Steps.outOfTime, onScreen: false, hasKeyboard: false) == nil)
        #expect(said(Steps.outOfTime) == "the refusal")
    }

    /// QotaFolio opens the page and the browser comes to the front with it, so the keyboard may be gone when this is said.
    @Test("The step that sends him to the browser is said as it arrives, though the browser has the keyboard by then")
    mutating func withoutTheKeyboard() {
        #expect(said(Steps.browser, hasKeyboard: false) == "the browser")
        #expect(said(Steps.code, hasKeyboard: false) == "the code ABCD-EFGH")
    }

    /// He approved in the browser, turned to another app, and then it came out that he has this account already.
    @Test("A sign-in that failed after he approved and turned away is said when he comes back, and not into the app he is in (`batteries-at-a-failure-that-came-while-he-had-turned-away`)")
    mutating func turnedAway() {
        #expect(said(.exchanging) == nil)
        #expect(said(Steps.alreadyAdded, hasKeyboard: false) == nil && spoken.heard == nil)
        #expect(said(Steps.alreadyAdded) == "the refusal" && spoken.heard == Steps.alreadyAdded)
        #expect(said(Steps.alreadyAdded) == nil && spoken.heard == Steps.alreadyAdded)
    }

    /// He refused in the browser. The view can draw it a moment before the panel, which comes forward, has the keyboard.
    @Test("A refusal that brings the panel forward is said once, as the panel gets the keyboard")
    mutating func saidAsItComesForward() {
        #expect(said(Steps.refused, hasKeyboard: false) == nil)
        #expect(said(Steps.refused) == "the refusal" && spoken.heard == Steps.refused)
        #expect(said(Steps.refused) == nil)
    }

    /// He heard that he had refused, pressed Start over, and went back to his work. Then the time ran out.
    @Test("Having heard one failure, he has not thereby heard the next")
    mutating func heardOfOneStep() {
        #expect(said(Steps.refused) == "the refusal" && spoken.heard == Steps.refused)
        #expect(said(.starting) == "the start" && said(Steps.outOfTime, hasKeyboard: false) == nil)
        #expect(spoken.heard == nil)
    }

    @Test("A sign-in that ends with nobody looking clears what was said, so the next one's form is said")
    mutating func overUnseen() {
        #expect(said(.naming) == "the form")
        #expect(said(nil, onScreen: false) == nil)
        #expect(said(.naming) == "the form")
    }

    @Test("A connected account is said by its name, and one with no name in the list as Account", arguments: [SignInPlace.panel, .settings])
    func connected(_ place: SignInPlace) {
        #expect(ConnectedWord.sentence(of: "Work", isHidden: false, in: place) == "Work connected")
        #expect(ConnectedWord.sentence(of: nil, isHidden: false, in: place) == "Account connected")
    }

    @Test("A hidden account that is connected is said on Settings, and not in the panel (`settings-reconnect-of-a-hidden-account`, `panel-reconnect-of-an-account-hidden-meanwhile`)")
    func connectedHidden() {
        #expect(ConnectedWord.sentence(of: "Work", isHidden: true, in: .panel) == nil)
        #expect(ConnectedWord.sentence(of: "Work", isHidden: true, in: .settings) == "Work connected")
    }

    @Test("Settings asks for the word when its sheet goes, and at no other moment")
    func settingsAsk() {
        #expect(ConnectedWord.settingsAskForIt(sheetWasAskedFor: true, isAskedFor: false))
        #expect(!ConnectedWord.settingsAskForIt(sheetWasAskedFor: false, isAskedFor: true))
        #expect(!ConnectedWord.settingsAskForIt(sheetWasAskedFor: false, isAskedFor: false))
        #expect(!ConnectedWord.settingsAskForIt(sheetWasAskedFor: true, isAskedFor: true))
    }
}
