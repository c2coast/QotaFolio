// Connect Claude Code, as the app holds it: whether Claude Code has this app's plugin, and the press that connects
// it. The Health list's line reads `state` and `failure`, and its step's button, in Settings and the first steps,
// calls `connect()`. The
// launch calls `keep()`, which points a link of QotaFolio's at this app again. Uninstall removes the link through
// its table of places, `UninstallPlaces`, and never through this.
//
// The app makes one for the home folder its launch names: the release's own home, or a scratch folder that a
// development build's or a lane's launch names. A build that names none has none, and connects nothing.
// `ClaudeCodeLink`, in app/outside/claude-code/, says what each step does.
import ClaudeCode
import Foundation
import Kit
import Observation

@MainActor @Observable
public final class ClaudeCodeConnection {
    /// Whether Claude Code has this app's plugin, as last read.
    public private(set) var state: Connection
    /// The system's words for why the last press made no link, as "Permission denied", until the next press.
    public private(set) var failure: String?

    @ObservationIgnored private let app: URL
    @ObservationIgnored private let home: URL

    public init(app: URL, home: URL) {
        (self.app, self.home) = (app, home)
        state = ClaudeCodeLink.connection(app: app, home: home)
    }

    /// Reads the state again, as after the person comes back to the app: he may have removed the link, or installed
    /// Claude Code, since.
    public func refresh() {
        let now = ClaudeCodeLink.connection(app: app, home: home)
        if now != state { state = now }
    }

    /// The press of Connect: makes the link to this app's plugin, or points a link of QotaFolio's at this app again.
    /// It leaves what is not QotaFolio's, and makes nothing where Claude Code's folder is missing. A session that was
    /// already open loads the plugin after `/reload-plugins`, and a new session loads it at its start.
    @discardableResult
    public func connect() -> ClaudeCodeLink.Done {
        let done = ClaudeCodeLink.apply(.connect, app: app, home: home)
        if case .failed(let code) = done {
            failure = String(cString: strerror(code))
        } else {
            failure = nil
        }
        refresh()
        return done
    }

    /// The launch's look: points a link of QotaFolio's at this app again, so a moved or replaced app stays connected.
    /// It makes no link where there is none.
    @discardableResult
    public func keep() -> ClaudeCodeLink.Done {
        let done = ClaudeCodeLink.apply(.keep, app: app, home: home)
        refresh()
        return done
    }
}
