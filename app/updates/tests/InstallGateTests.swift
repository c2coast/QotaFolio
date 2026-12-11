import Foundation
import Testing

/// The moment an update installs, against moments of a person at the Mac written out by hand. Each case counts the
/// installs: the install quits the app, so it runs at most once.
struct InstallGateTests {
    final class Installs {
        var count = 0
    }

    func offered(after moments: [(panelOpen: Bool, appActive: Bool)] = []) -> (InstallGate, Installs) {
        var gate = InstallGate()
        let installs = Installs()
        for moment in moments { gate.see(panelOpen: moment.panelOpen, appActive: moment.appActive) }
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
        gate.see(panelOpen: true, appActive: false)
        #expect(installs.count == 0)
        gate.see(panelOpen: false, appActive: false)
        #expect(installs.count == 1)
    }

    @Test func `with QotaFolio the active app, it waits until another app is`() {
        var (gate, installs) = offered(after: [(false, true)])
        #expect(installs.count == 0)
        gate.see(panelOpen: false, appActive: false)
        #expect(installs.count == 1)
    }

    @Test func `with both, it waits until neither holds`() {
        var (gate, installs) = offered(after: [(true, true)])
        gate.see(panelOpen: false, appActive: true)
        #expect(installs.count == 0)
        gate.see(panelOpen: true, appActive: false)
        #expect(installs.count == 0)
        gate.see(panelOpen: false, appActive: false)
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
        gate.see(panelOpen: false, appActive: false)
        #expect(installs.count == 1)
        // The quit is cancelled, and the person goes on: into Settings, to another app, the panel open and closed.
        gate.see(panelOpen: false, appActive: true)
        gate.see(panelOpen: false, appActive: false)
        gate.see(panelOpen: true, appActive: false)
        gate.see(panelOpen: false, appActive: false)
        #expect(installs.count == 1)
    }
}
