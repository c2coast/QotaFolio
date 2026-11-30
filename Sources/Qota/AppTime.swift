import Foundation

/// The clock the app beside this store runs on, so `qota` says each account at the time the panel says it.
///
/// A Debug build of a lane runs on a recording, and its store's times are the recording's: the stage keeps
/// its clock beside the store, and this process runs on that clock and in the recording's zone. Every other
/// app runs on the Mac's clock.
func clock(besideStore store: URL) -> AppClock {
    #if DEBUG
    if let stage = try? StageClock.read(StageClock.file(besideStore: store)) {
        stage.enterZone()
        return stage.clock
    }
    #endif
    return .mac
}
