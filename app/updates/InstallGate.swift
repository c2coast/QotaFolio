import Foundation

/// When a downloaded update installs. Sparkle downloads and prepares a new version by itself, then hands the app the
/// install, and the app chooses the moment: at once, unless the person is using QotaFolio. He uses it while its panel
/// is open or a sign-in waits on him in the browser, neither of which makes the app active, or while QotaFolio is the
/// active app, which Settings and Uninstall's sheet make it. The install waits for the first moment that neither
/// holds, and then quits the app, swaps the bundle and starts the new version.
///
/// The gate calls the install once. Sparkle installs at any quit in any case, so an install the gate held is not lost
/// when the person quits first. A quit that QotaFolio cancels is Uninstall's, while it removes the app, and the install
/// must not follow it: the gate does not call it again, and Uninstall removes the staged copy with the app's caches,
/// so Sparkle's own install at the person's last quit finds nothing to install.
nonisolated struct InstallGate {
    private var install: (() -> Void)?
    private var inUse = false
    private var appActive = false

    /// Sparkle has a new version ready to install: install it now, or at the first moment the person leaves QotaFolio.
    mutating func offer(_ install: @escaping () -> Void) {
        self.install = install
        release()
    }

    /// What the person is doing with QotaFolio now: whether he uses it outside its windows, its panel open or a sign-in
    /// waiting on him, and whether it is the active app.
    mutating func see(inUse: Bool, appActive: Bool) {
        (self.inUse, self.appActive) = (inUse, appActive)
        release()
    }

    private mutating func release() {
        guard let install, !inUse, !appActive else { return }
        self.install = nil
        install()
    }
}
