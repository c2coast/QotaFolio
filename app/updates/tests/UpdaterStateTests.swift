import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// Whether this copy updates itself, from what the updater holds, at moments counted by hand from a start at noon.
struct UpdaterStateTests {
    let noon = Date(timeIntervalSinceReferenceDate: 820_000_000)
    let hour: TimeInterval = 60 * 60

    func at(_ hours: Double, plus seconds: TimeInterval = 0) -> Date {
        noon.addingTimeInterval(hours * hour + seconds)
    }

    @Test func `a copy with the switch on and no failed look updates itself`() {
        #expect(UpdaterState(readOnly: false, automatic: true).updating(at: noon) == .automatic)
    }

    @Test func `a copy from a read-only place says so first, whatever its switch and its looks`() {
        var state = UpdaterState(readOnly: true, automatic: false, refusal: "The feed is not signed.")
        state.looked(failing: "The network is down.", at: at(0))
        #expect(state.updating(at: at(48)) == .readOnly)
        state.automatic = true
        #expect(state.updating(at: at(48)) == .readOnly)
    }

    @Test func `a copy switched off is off, whatever its looks`() {
        var state = UpdaterState(readOnly: false, automatic: false, refusal: "The key is not 32 bytes.")
        state.looked(failing: "The network is down.", at: at(0))
        #expect(state.updating(at: at(48)) == .off)
    }

    @Test func `an updater that did not start is failing at once, with Sparkle's words`() {
        let state = UpdaterState(readOnly: false, automatic: true, refusal: "The key is not 32 bytes.")
        #expect(state.updating(at: noon) == .failing("The key is not 32 bytes."))
    }

    @Test func `looks that fail are failing only after a whole day of them`() {
        var state = UpdaterState(readOnly: false, automatic: true)
        state.looked(failing: "The network is down.", at: at(0))
        #expect(state.updating(at: at(1)) == .automatic)
        state.looked(failing: "The network is down.", at: at(1))
        state.looked(failing: "The feed could not be read.", at: at(23))
        #expect(state.updating(at: at(24)) == .automatic)
        #expect(state.updating(at: at(24, plus: 1)) == .failing("The feed could not be read."))
    }

    @Test func `a look that succeeds ends the run, and the day counts from the next failed look`() {
        var state = UpdaterState(readOnly: false, automatic: true)
        state.looked(failing: "The network is down.", at: at(0))
        state.looked(failing: nil, at: at(20))
        state.looked(failing: "The network is down.", at: at(21))
        #expect(state.updating(at: at(30)) == .automatic)
        #expect(state.updating(at: at(45)) == .automatic)
        #expect(state.updating(at: at(45, plus: 1)) == .failing("The network is down."))
        state.looked(failing: nil, at: at(46))
        #expect(state.updating(at: at(46)) == .automatic)
    }

    @Test func `the switch turned on again goes back to what the looks say`() {
        var state = UpdaterState(readOnly: false, automatic: false)
        state.looked(failing: "The network is down.", at: at(0))
        state.automatic = true
        #expect(state.updating(at: at(25)) == .failing("The network is down."))
    }
}
