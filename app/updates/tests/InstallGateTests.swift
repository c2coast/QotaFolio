import Foundation
@testable import QotaFolioKit
import Testing

/// The moment an update installs, against moments of a person at the Mac written out by hand. Each case counts the
/// installs: the install quits the app, so it runs at most once.
struct InstallGateTests {
    final class Installs {
        var count = 0
    }

    func offered(after moments: [(inUse: Bool, appActive: Bool)] = []) -> (InstallGate, Installs) {
        var gate = InstallGate()
        let installs = Installs()
        for moment in moments { gate.see(inUse: moment.inUse, appActive: moment.appActive) }
        gate.offer { installs.count += 1 }
        return (gate, installs)
    }

    @Test func `with the panel closed and another app in front, it installs at once`() {
        let (_, installs) = offered(after: [(false, false)])
        #expect(installs.count == 1)
    }

    @Test func `before the app has said anything of the person, it installs at once`() {
        let (_, installs) = offered()
        #expect(installs.count == 1)
    }

    @Test func `with the panel open, it waits until the panel closes`() {
        var (gate, installs) = offered(after: [(true, false)])
        #expect(installs.count == 0)
        gate.see(inUse: true, appActive: false)
        #expect(installs.count == 0)
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
    }

    @Test func `with QotaFolio the active app, it waits until another app is`() {
        var (gate, installs) = offered(after: [(false, true)])
        #expect(installs.count == 0)
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
    }

    @Test func `with both, it waits until neither holds`() {
        var (gate, installs) = offered(after: [(true, true)])
        gate.see(inUse: false, appActive: true)
        #expect(installs.count == 0)
        gate.see(inUse: true, appActive: false)
        #expect(installs.count == 0)
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
    }

    /// A sign-in waits on the person in the browser, which is the active app, with the panel closed.
    @Test func `while a sign-in waits in the browser, it waits until the sign-in is over`() {
        var (gate, installs) = offered(after: [(true, false)])
        gate.see(inUse: true, appActive: false)
        #expect(installs.count == 0)
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
    }

    @Test func `the newest moment counts: a panel opened and closed before the offer holds nothing`() {
        let (_, installs) = offered(after: [(true, true), (true, false), (false, false)])
        #expect(installs.count == 1)
    }

    /// The install asks the app to quit, and Uninstall cancels that quit while it removes the app. The install then
    /// waits for the person's own quit, which Sparkle installs at, and the gate never calls it again.
    @Test func `after the install was called, a quit that is cancelled is followed by no second install`() {
        var (gate, installs) = offered(after: [(false, true)])
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
        // The quit is cancelled, and the person goes on: into Settings, to another app, the panel open and closed.
        gate.see(inUse: false, appActive: true)
        gate.see(inUse: false, appActive: false)
        gate.see(inUse: true, appActive: false)
        gate.see(inUse: false, appActive: false)
        #expect(installs.count == 1)
    }
}
