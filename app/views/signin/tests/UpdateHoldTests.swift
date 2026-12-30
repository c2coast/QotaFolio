@testable import QotaFolioKit
import Testing

/// Which moments of a sign-in hold a new version from installing, each worked out by hand from what the person is
/// doing: a sign-in that waits on him or is finishing holds it, and one he names or that is over does not.
@Suite("When an update waits for a sign-in")
struct UpdateHoldTests {
    @Test("A sign-in that starts, waits in the browser or on a code, or is finishing holds the install, with the panel away",
          arguments: [.starting, Steps.browser, Steps.code, .exchanging, .storing] as [AccountFlowPhase])
    func holds(_ step: AccountFlowPhase) {
        #expect(UpdateHold.holds(panelIsOpen: false, step: step))
    }

    @Test("No sign-in and one that failed hold nothing, with the panel away", arguments: [nil, Steps.refused, Steps.outOfTime] as [AccountFlowPhase?])
    func holdsNothing(_ step: AccountFlowPhase?) {
        #expect(!UpdateHold.holds(panelIsOpen: false, step: step))
    }

    /// A fault, held as it is: on Settings the panel is closed, so once he turns to another app an update installs, and
    /// Settings goes with the name he was typing.
    @Test("FAULT: naming an account holds nothing with the panel away, which is so on Settings")
    func namingOnSettings() {
        #expect(!UpdateHold.holds(panelIsOpen: false, step: .naming))
    }

    @Test("An open panel holds the install, whatever the sign-in does")
    func openPanel() {
        #expect(([nil] + Steps.all).allSatisfy { UpdateHold.holds(panelIsOpen: true, step: $0) })
    }
}
