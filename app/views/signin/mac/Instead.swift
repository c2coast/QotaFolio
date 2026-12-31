/// What `tools/signin-places` puts in the place of something that SwiftUI does by itself: it is told of each change, and
/// SwiftUI does nothing. It is a class, so that SwiftUI compares it by identity and draws nothing again for it. The app
/// makes none.
@MainActor final class Instead<Change> {
    let changes: (Change) -> Void

    init(_ changes: @escaping (Change) -> Void) { self.changes = changes }
}
