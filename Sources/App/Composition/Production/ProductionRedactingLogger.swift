import Foundation
import OSLog
import QotaFolioKit
import QotaFolioModel

nonisolated final class ProductionRedactingLogger: RedactingLog, Sendable {
    // The running bundle's identifier, not the shipping one, so a `.dev` build's lines land in
    // its own subsystem: `log stream --predicate 'subsystem == "net.c2coast.QotaFolio.dev"'` —
    // the documented way to watch a development build — sees them.
    private let logger = Logger(
        subsystem: AppIdentity.current.bundleID,
        category: "runtime"
    )

    func emit(_ event: DiagEvent) {
        logger.log(level: Self.level(for: event), "\(event.line, privacy: .public)")
    }

    private static func level(for event: DiagEvent) -> OSLogType {
        switch event.level {
        case .info: .info
        case .kept: .default
        case .error: .error
        }
    }
}
