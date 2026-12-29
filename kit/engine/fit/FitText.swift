import Foundation

/// What `qota usage` prints when it is given a launch.
public enum FitText {
    public static func text(
        _ launch: FanOut, _ accounts: [Account], hidden: [Account], readings: [[SentReading]], askings: [Asking],
        record: WorkRecord, words: TimeWords, sessionWeek: SessionWeek?
    ) -> String {
        fatalError("the arithmetic's piece writes this")
    }
}
