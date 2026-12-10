import Darwin
import Dispatch
import Foundation
import Hub

/// `tools/hub`: the app's real hub on a socket path it is given, until Ctrl-C or SIGTERM stops it and
/// removes the socket's file. The shell script `tools/hub` builds this.
@main
enum HubTool {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 1, !arguments[0].hasPrefix("-") else { say("usage: tools/hub <socket path>"); exit(64) }
        let socket = URL(filePath: arguments[0])
        let hub = Hub(socket: socket)
        do {
            try await hub.start()
        } catch {
            say("tools/hub: \(error)")
            exit(1)
        }

        let (stops, stop) = AsyncStream.makeStream(of: Int32.self)
        let sources = [SIGINT, SIGTERM].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { @Sendable in stop.yield(number) }
            source.resume()
            return source
        }
        say("tools/hub: answering on \(socket.path), pid \(getpid()). Ctrl-C stops it.")
        for await _ in stops { break }
        await hub.stop()
        sources.forEach { $0.cancel() }
        say("tools/hub: stopped, and the socket's file is removed.")
    }

    static func say(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}
